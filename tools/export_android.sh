#!/usr/bin/env bash
# Exports a signed arm64-v8a debug APK headlessly, then checks what it asks of the phone.
#
# Usage: tools/export_android.sh [output.apk]
#   default output: build/android/battle-evolution-v<version>-<short sha>.apk
#
# Environment:
#   DEBUG_KEYSTORE       keystore to sign with. Default: the editor's own debug keystore,
#                        which is per machine, so its APKs cannot update ones signed elsewhere.
#   DEBUG_KEYSTORE_USER  key alias (default androiddebugkey)
#   DEBUG_KEYSTORE_PASS  keystore and key password (default android)
#   ANDROID_HOME         Android SDK with build-tools/ (apksigner) and platform-tools/.
#                        When unset, the apksigner and adb on PATH are used (Ubuntu packages
#                        `apksigner` and `adb`), for machines that cannot reach dl.google.com.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot

if [[ ! -f "$GODOT_TEMPLATES_DIR/android_debug.apk" ]]; then
	echo "error: Android export templates missing in $GODOT_TEMPLATES_DIR." \
		"Run tools/install_godot.sh." >&2
	exit 1
fi
"$(dirname "$0")/check_version.sh"

version="$(project_version)"
short_sha="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo nogit)"
output="$(realpath -m "${1:-$REPO_ROOT/build/android/battle-evolution-v$version-$short_sha.apk}")"
mkdir -p "$(dirname "$output")"

resolve_sdk() {
	if [[ -n "${ANDROID_HOME:-}" ]]; then
		echo "$ANDROID_HOME"
		return
	fi
	local apksigner adb sdk
	apksigner="$(command -v apksigner || true)"
	adb="$(command -v adb || true)"
	if [[ -z "$apksigner" || -z "$adb" ]]; then
		echo "error: set ANDROID_HOME, or install apksigner and adb." >&2
		exit 1
	fi
	# Godot's SDK check (editor/export/android_sdk_manager.cpp) wants these folders to exist:
	# build-tools/$ANDROID_BUILD_TOOLS_VERSION, platforms/$ANDROID_PLATFORM, cmdline-tools/latest,
	# platform-tools (with adb). A non-Gradle export only runs apksigner, so the other folders can
	# stay empty. The distro apksigner is older than the folder name claims; signing a debug APK
	# has not changed between those versions.
	local tools="$GODOT_INSTALL_DIR/android-sdk-from-path/build-tools/$ANDROID_BUILD_TOOLS_VERSION"
	sdk="$GODOT_INSTALL_DIR/android-sdk-from-path"
	mkdir -p "$tools" "$sdk/platform-tools" "$sdk/platforms/$ANDROID_PLATFORM" \
		"$sdk/cmdline-tools/latest"
	ln -sf "$apksigner" "$tools/apksigner"
	ln -sf "$adb" "$sdk/platform-tools/adb"
	echo "$sdk"
}

resolve_java_home() {
	if [[ -n "${JAVA_HOME:-}" ]]; then
		echo "$JAVA_HOME"
	else
		dirname "$(dirname "$(readlink -f "$(command -v java)")")"
	fi
}

set_editor_setting() { # file key value
	local file="$1" key="$2" value="$3"
	if grep -q "^$key = " "$file"; then
		sed -i "s|^$key = .*|$key = \"$value\"|" "$file"
	else
		echo "$key = \"$value\"" >>"$file"
	fi
}

android_sdk="$(resolve_sdk)"
java_home="$(resolve_java_home)"
settings="$GODOT_INSTALL_DIR/editor_data/editor_settings-$(cut -d. -f1,2 <<<"${GODOT_VERSION%%-*}").tres"
if [[ ! -f "$settings" ]]; then
	# The first editor start writes default settings and a per-machine debug keystore.
	"$GODOT_BIN" --headless --path "$REPO_ROOT" --editor --quit >/dev/null 2>&1 || true
fi
set_editor_setting "$settings" export/android/android_sdk_path "$android_sdk"
set_editor_setting "$settings" export/android/java_sdk_path "$java_home"

export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="${DEBUG_KEYSTORE:-$GODOT_INSTALL_DIR/editor_data/keystores/debug.keystore}"
export GODOT_ANDROID_KEYSTORE_DEBUG_USER="${DEBUG_KEYSTORE_USER:-androiddebugkey}"
export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="${DEBUG_KEYSTORE_PASS:-android}"
if [[ ! -f "$GODOT_ANDROID_KEYSTORE_DEBUG_PATH" ]]; then
	echo "error: keystore not found: $GODOT_ANDROID_KEYSTORE_DEBUG_PATH" >&2
	exit 1
fi

ensure_imported
rm -f "$output"
echo "Exporting v$version ($short_sha) to $output"
"$GODOT_BIN" --headless --path "$REPO_ROOT" --export-debug "Android Debug" "$output"
if [[ ! -s "$output" ]]; then
	echo "error: Godot did not produce $output" >&2
	exit 1
fi

manifest="$(python3 -I "$REPO_ROOT/tools/lib/apk_manifest.py" "$output")"
echo "Manifest: $manifest" | tr -s ' \n' ' '
echo
python3 -I - "$manifest" <<'PY'
import json, sys
m = json.loads(sys.argv[1])
problems = []
if m["package"] != "com.personal.battleevolution":
    problems.append(f"package is {m['package']}")
if m["permissions"]:
    problems.append(f"APK requests permissions {m['permissions']}; CLAUDE.md rule 2.1 allows none")
for p in problems:
    print("error:", p, file=sys.stderr)
sys.exit(1 if problems else 0)
PY

apksigner_bin="$(find -L "$android_sdk/build-tools" -maxdepth 2 -name apksigner -type f | sort -V | tail -1)"
"$apksigner_bin" verify --print-certs "$output" 2>/dev/null | grep -E 'Signer #1 certificate (DN|SHA-256)'
echo "APK: $output ($(du -h "$output" | cut -f1))"
