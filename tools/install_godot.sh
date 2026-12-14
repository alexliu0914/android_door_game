#!/usr/bin/env bash
# Installs the Godot editor and export templates pinned in .godot-version.
# Safe to re-run: each part is skipped when already present.
#
# Usage: tools/install_godot.sh [--no-templates]
#   --no-templates  editor only; enough for tools/check.sh, not for tools/export_android.sh
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

BASE_URL="https://github.com/godotengine/godot/releases/download/$GODOT_VERSION"
EDITOR_ZIP="Godot_v${GODOT_VERSION}_linux.x86_64.zip"
TEMPLATES_TPZ="Godot_v${GODOT_VERSION}_export_templates.tpz"

download() {
	local name="$1" dest="$2"
	echo "Downloading $name"
	curl --fail --location --retry 4 --retry-delay 5 --silent --show-error -o "$dest" "$BASE_URL/$name"
}

verify() {
	local name="$1" file="$2" sums="$3"
	local expected
	expected="$(awk -v n="$name" '$2 == n {print $1}' "$sums")"
	if [[ -z "$expected" ]]; then
		echo "error: $name not listed in SHA512-SUMS.txt" >&2
		exit 1
	fi
	echo "$expected  $file" | sha512sum --check --quiet -
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

need_editor=1
[[ -x "$GODOT_INSTALL_DIR/godot" ]] && need_editor=0
need_templates=1
[[ -f "$GODOT_TEMPLATES_DIR/android_debug.apk" || "${1:-}" == "--no-templates" ]] && need_templates=0

if ((need_editor == 0 && need_templates == 0)); then
	echo "Godot $GODOT_VERSION already installed: $GODOT_INSTALL_DIR/godot"
	exit 0
fi

download SHA512-SUMS.txt "$work/SHA512-SUMS.txt"

if ((need_editor)); then
	download "$EDITOR_ZIP" "$work/$EDITOR_ZIP"
	verify "$EDITOR_ZIP" "$work/$EDITOR_ZIP" "$work/SHA512-SUMS.txt"
	mkdir -p "$GODOT_INSTALL_DIR"
	unzip -q -o "$work/$EDITOR_ZIP" -d "$work/editor"
	install -m 0755 "$work/editor/Godot_v${GODOT_VERSION}_linux.x86_64" "$GODOT_INSTALL_DIR/godot"
	# Self-contained mode keeps editor settings next to the binary, away from the user's own Godot.
	touch "$GODOT_INSTALL_DIR/._sc_"
else
	echo "Editor already installed, skipping"
fi

if ((need_templates)); then
	download "$TEMPLATES_TPZ" "$work/$TEMPLATES_TPZ"
	verify "$TEMPLATES_TPZ" "$work/$TEMPLATES_TPZ" "$work/SHA512-SUMS.txt"
	mkdir -p "$GODOT_TEMPLATES_DIR"
	# Only the Android templates are needed; the full archive is ~1 GB unpacked.
	unzip -q -o -j "$work/$TEMPLATES_TPZ" 'templates/android_*' 'templates/version.txt' -d "$GODOT_TEMPLATES_DIR"
else
	echo "Export templates already installed, skipping"
fi

echo "Installed Godot $GODOT_VERSION"
echo "  editor:    $GODOT_INSTALL_DIR/godot"
echo "  templates: $GODOT_TEMPLATES_DIR"
"$GODOT_INSTALL_DIR/godot" --headless --version
