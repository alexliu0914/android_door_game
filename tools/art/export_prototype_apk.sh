#!/usr/bin/env bash
# Exports the P4-A6.0 art prototype as its own Android app, apart from the game.
#
# Usage: tools/art/export_prototype_apk.sh [--release] [--diag] [output.apk]
#   default output: build/android/be-art-prototype-<short sha>-<debug|release>.apk
#   --diag  the soldier drawing diagnostics instead (prototypes/diag/, P4-A6.1): the game's own
#           battle with a panel, as com.personal.battleevolution.diag, be-diag-<sha>-<build>.apk
#
# The app id is com.personal.battleevolution.artproto, so it installs beside the game and cannot
# touch its save. It opens straight into prototypes/infantry/r5/r5_preview.tscn and asks for no
# permission at all. Nothing in the repository changes: the export runs on a temporary copy of
# the project whose main scene and package are rewritten, through tools/export_android.sh, so
# signing and the manifest checks are the game's own. Environment: as tools/export_android.sh.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

PACKAGE="com.personal.battleevolution.artproto"
name="BE Art Prototype"
scene="res://prototypes/infantry/r5/r5_preview.tscn"
file="be-art-prototype"
vibrate="false"
build="debug"
output_arg=""
for arg in "$@"; do
	if [[ "$arg" == "--release" ]]; then
		build="release"
	elif [[ "$arg" == "--diag" ]]; then
		PACKAGE="com.personal.battleevolution.diag"
		name="BE Diagnostics"
		scene="res://prototypes/diag/diag.tscn"
		file="be-diag"
		# It plays the real game, which vibrates.
		vibrate="true"
	elif [[ "$arg" == -* || -n "$output_arg" ]]; then
		echo "usage: tools/art/export_prototype_apk.sh [--release] [--diag] [output.apk]" >&2
		exit 2
	else
		output_arg="$arg"
	fi
done
short_sha="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo nogit)"
output="$(realpath -m "${output_arg:-$REPO_ROOT/build/android/$file-$short_sha-$build.apk}")"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
tar -C "$REPO_ROOT" --exclude=./.git --exclude=./.godot --exclude=./build --exclude=./tools/art/r5/out -cf - . | tar -C "$stage" -xf -

sed -i \
	-e 's|^config/name=.*|config/name="'"$name"'"|' \
	-e 's|^run/main_scene=.*|run/main_scene="'"$scene"'"|' \
	"$stage/project.godot"
sed -i \
	-e "s|^package/unique_name=.*|package/unique_name=\"$PACKAGE\"|" \
	-e "s|^package/name=.*|package/name=\"$name\"|" \
	-e "s|^permissions/vibrate=.*|permissions/vibrate=$vibrate|" \
	-e 's|, prototypes/\*"|"|' \
	"$stage/export_presets.cfg"
if grep -q 'prototypes/\*' "$stage/export_presets.cfg"; then
	echo "error: the staged export presets still exclude prototypes/" >&2
	exit 1
fi

args=()
[[ "$build" == "release" ]] && args+=(--release)
EXPECTED_PACKAGE="$PACKAGE" "$stage/tools/export_android.sh" "${args[@]}" "$output"
