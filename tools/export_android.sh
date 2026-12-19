#!/usr/bin/env bash
# Exports a signed arm64-v8a APK headlessly, then checks what it asks of the phone.
#
# Usage: tools/export_android.sh [--release] [output.apk]
#   --release       export preset "Android Release" (release template: no debug menu, the build
#                   used for performance numbers, DECISIONS.md D16). Default: "Android Debug".
#   default output: build/android/battle-evolution-v<version>-<short sha>-<debug|release>.apk
#
# Environment:
#   DEBUG_KEYSTORE       keystore to sign with, for both debug and release exports until a real
#                        release key exists (DECISIONS.md D15). Default: the editor's own debug
#                        keystore, which is per machine, so its APKs cannot update ones signed
#                        elsewhere.
#   DEBUG_KEYSTORE_USER  key alias (default androiddebugkey)
#   DEBUG_KEYSTORE_PASS  keystore and key password (default android)
#   ANDROID_HOME         Android SDK with build-tools/ (apksigner) and platform-tools/.
#                        When unset, the apksigner and adb on PATH are used (Ubuntu packages
#                        `apksigner` and `adb`), for machines that cannot reach dl.google.com.
#   EXPECTED_PACKAGE     application id the APK must carry. Default: the game's. Only
#                        tools/art/export_prototype_apk.sh sets it, for the art prototype.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot

build="debug"
output_arg=""
for arg in "$@"; do
	if [[ "$arg" == "--release" ]]; then
		build="release"
	elif [[ "$arg" == -* || -n "$output_arg" ]]; then
		echo "usage: tools/export_android.sh [--release] [output.apk]" >&2
		exit 2
	else
		output_arg="$arg"
	fi
done
preset="Android Debug"
[[ "$build" == "release" ]] && preset="Android Release"

if [[ ! -f "$GODOT_TEMPLATES_DIR/android_$build.apk" ]]; then
	echo "error: Android $build export template missing in $GODOT_TEMPLATES_DIR." \
		"Run tools/install_godot.sh." >&2
	exit 1
fi
"$(dirname "$0")/check_version.sh"

version="$(project_version)"
short_sha="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo nogit)"
default_output="$REPO_ROOT/build/android/battle-evolution-v$version-$short_sha-$build.apk"
output="$(realpath -m "${output_arg:-$default_output}")"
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

keystore="${DEBUG_KEYSTORE:-$GODOT_INSTALL_DIR/editor_data/keystores/debug.keystore}"
if [[ ! -f "$keystore" ]]; then
	echo "error: keystore not found: $keystore" >&2
	exit 1
fi
# Release exports use the same key as debug ones until a real release key exists (D15).
for kind in DEBUG RELEASE; do
	export "GODOT_ANDROID_KEYSTORE_${kind}_PATH=$keystore"
	export "GODOT_ANDROID_KEYSTORE_${kind}_USER=${DEBUG_KEYSTORE_USER:-androiddebugkey}"
	export "GODOT_ANDROID_KEYSTORE_${kind}_PASSWORD=${DEBUG_KEYSTORE_PASS:-android}"
done

ensure_imported
rm -f "$output"
echo "Exporting v$version ($short_sha) $build build to $output"
"$GODOT_BIN" --headless --path "$REPO_ROOT" "--export-$build" "$preset" "$output"
if [[ ! -s "$output" ]]; then
	echo "error: Godot did not produce $output" >&2
	exit 1
fi

manifest="$(python3 -I "$REPO_ROOT/tools/lib/apk_manifest.py" "$output")"
echo "Manifest: $manifest" | tr -s ' \n' ' '
echo
python3 -I - "$manifest" "${EXPECTED_PACKAGE:-com.personal.battleevolution}" <<'PY'
import json, sys
m = json.loads(sys.argv[1])
problems = []
if m["package"] != sys.argv[2]:
    problems.append(f"package is {m['package']}")
# VIBRATE is the only permission (DECISIONS.md D18); INTERNET and everything else stay forbidden.
extra = [p for p in m["permissions"] if p != "android.permission.VIBRATE"]
if extra:
    problems.append(f"APK requests permissions {extra}; only android.permission.VIBRATE is allowed (D18)")
for p in problems:
    print("error:", p, file=sys.stderr)
sys.exit(1 if problems else 0)
PY

apksigner_bin="$android_sdk/build-tools/$ANDROID_BUILD_TOOLS_VERSION/apksigner"
certs="$("$apksigner_bin" verify --print-certs "$output")"
grep -E 'Signer #1 certificate (DN|SHA-256)' <<<"$certs"
echo "APK: $output ($build, $(du -h "$output" | cut -f1))"
