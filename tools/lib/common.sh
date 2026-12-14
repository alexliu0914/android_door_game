#!/usr/bin/env bash
# Shared helpers sourced by tools/*.sh. Not meant to be run directly.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GODOT_VERSION="$(tr -d '[:space:]' <"$REPO_ROOT/.godot-version")"
# Godot names its template folder "4.8.stable" for the release tag "4.8-stable".
GODOT_TEMPLATE_VERSION="${GODOT_VERSION/-/.}"
GODOT_INSTALL_DIR="${GODOT_INSTALL_DIR:-$HOME/.cache/battle-evolution/godot/$GODOT_VERSION}"
# install_godot.sh puts the editor in self-contained mode, so its data lives in editor_data/.
GODOT_TEMPLATES_DIR="$GODOT_INSTALL_DIR/editor_data/export_templates/$GODOT_TEMPLATE_VERSION"
GODOT_BIN="${GODOT_BIN:-$GODOT_INSTALL_DIR/godot}"
# Android SDK packages Godot $GODOT_VERSION refuses to export without.
ANDROID_BUILD_TOOLS_VERSION="36.1.0"
ANDROID_PLATFORM="android-36"

project_version() {
	sed -n 's/^config\/version="\(.*\)"$/\1/p' "$REPO_ROOT/project.godot"
}

require_godot() {
	if [[ ! -x "$GODOT_BIN" ]]; then
		echo "error: Godot $GODOT_VERSION not found at $GODOT_BIN. Run tools/install_godot.sh first." >&2
		exit 1
	fi
}

# The editor must import resources before scripts with class_name or preloads resolve: once in
# a fresh checkout, and again whenever a script is newer than the class cache (a new class_name
# is otherwise unknown to headless runs and fails as a parse error).
ensure_imported() {
	local cache="$REPO_ROOT/.godot/global_script_class_cache.cfg"
	if [[ ! -d "$REPO_ROOT/.godot/imported" || ! -f "$cache" ]] ||
		[[ -n "$(find "$REPO_ROOT/src" "$REPO_ROOT/tests" -name '*.gd' -newer "$cache" -print -quit)" ]]; then
		"$GODOT_BIN" --headless --path "$REPO_ROOT" --import >/dev/null 2>&1 || true
		# A failed import leaves no cache; the caller's own Godot run then shows the real error.
		if [[ -f "$cache" ]]; then
			touch "$cache"
		fi
	fi
}

# Android versionCode derived from config/version (MAJOR*10000 + MINOR*100 + PATCH), so the
# version in project.godot stays the only source and every milestone installs as an upgrade.
expected_version_code() {
	local major minor patch
	IFS=. read -r major minor patch <<<"$(project_version)"
	echo $((10#$major * 10000 + 10#$minor * 100 + 10#$patch))
}

# One line per export preset (debug and release).
preset_version_codes() {
	sed -n 's/^version\/code=\([0-9]*\)$/\1/p' "$REPO_ROOT/export_presets.cfg"
}
