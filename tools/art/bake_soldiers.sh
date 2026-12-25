#!/usr/bin/env bash
# Makes the game's soldier files in assets/infantry/r5/ from the approved R5 art source in
# prototypes/infantry/r5/models/ (which tools/art/r5/game/build_game.py --install rebuilds from
# code). Run it after the source changed; tests/view/test_soldier_assets.gd fails until then.
#
# Usage: tools/art/bake_soldiers.sh
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
require_godot
ensure_imported

source_dir="$REPO_ROOT/prototypes/infantry/r5/models"
out="$REPO_ROOT/assets/infantry/r5"
mkdir -p "$out"/{models,textures,animations}
for lod in standard lite; do
	for map in base normal orm; do
		target="$out/textures/soldier_${lod}_$map.png"
		cp "$source_dir/infantry_r5_${lod}_$map.png" "$target"
		# The import settings are part of the look; the uid and the imported paths are the file's own.
		if [[ ! -f "$target.import" ]]; then
			{
				printf '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n'
				sed -n '/^\[params\]/,$p' "$source_dir/infantry_r5_${lod}_$map.png.import"
			} >"$target.import"
		fi
	done
done
"$GODOT_BIN" --headless --path "$REPO_ROOT" --import >/dev/null 2>&1
"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://tools/art/bake_soldiers.gd
