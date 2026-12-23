#!/usr/bin/env bash
# Renders every P4-A6.0-R2 review picture and video from the committed models.
#
# Usage: tools/art/capture_previews.sh [--no-blender] [--no-video] [output_dir]
#   --no-blender  skip the Cycles turnarounds (pictures 01-04), which need bpy
#                 (tools/art/requirements.txt)
#   --no-video    skip the six MP4s, which need ffmpeg
#   default output: build/art_preview
#
# Picture 04 puts the concept turnaround next to R2. The concept art is not in this branch: set
# CONCEPT_ART to infantry-turnaround.png, or have the art reference branch fetched
# (origin/docs/p4a6-art-reference); without either the picture is skipped.
#
# The Godot pictures are drawn by the engine in a real GL context: on a machine without a display
# that is Xvfb with Mesa's software rasteriser. They show what the renderer draws; their speed
# says nothing about a phone. The videos are encoded from frames rendered offline at a fixed 30
# frames per second, so their smoothness is not a frame rate measurement either.
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
require_godot

blender=1
video=1
out="$REPO_ROOT/build/art_preview"
for arg in "$@"; do
	case "$arg" in
	--no-blender) blender=0 ;;
	--no-video) video=0 ;;
	-*)
		echo "usage: tools/art/capture_previews.sh [--no-blender] [--no-video] [output_dir]" >&2
		exit 2
		;;
	*) out="$(realpath -m "$arg")" ;;
	esac
done
python="${ART_PYTHON:-python3}"
raw="$out/raw"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$raw"
# Without this Godot imports the pictures as textures and the game's APK would pack them.
touch "$out/.gdignore"
"$python" "$REPO_ROOT/tools/art/capture_plans.py" "$work/plans"

# capture <plan name> <WxH> <dir>
capture() {
	local plan="$1" size="$2" dir="$3" log="$work/godot.log" runner=()
	if [[ -z "${DISPLAY:-}" ]]; then
		runner=(xvfb-run -a -s "-screen 0 ${size}x24")
	fi
	"${runner[@]}" "$GODOT_BIN" --path "$REPO_ROOT" --rendering-driver opengl3 \
		--resolution "$size" --fixed-fps 30 -s prototypes/infantry/capture_cli.gd -- \
		--out "$dir" --plan "$work/plans/$plan.json" >"$log" 2>&1 || {
		cat "$log" >&2
		exit 1
	}
	# A shader that fails to compile still lets the run finish, drawing nothing.
	if grep -E 'SHADER ERROR|SCRIPT ERROR|Parse Error' "$log" >&2; then
		echo "capture_previews: errors in the Godot output above" >&2
		exit 1
	fi
}

# encode <clip> <output name>: one clip as it was rendered
encode() {
	ffmpeg -y -loglevel error -framerate 30 -i "$work/frames/$1_%05d.png" \
		-c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart "$out/$2.mp4"
}

# encode_pair <left clip> <right clip> <left label> <right label> <output name>
encode_pair() {
	"$python" - "$work/label.png" "$3" "$4" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont

strip = Image.new("RGB", (1440, 64), (18, 24, 38))
draw = ImageDraw.Draw(strip)
font = ImageFont.load_default(size=36)
draw.text((24, 10), sys.argv[2], font=font, fill=(240, 244, 255))
draw.text((744, 10), sys.argv[3], font=font, fill=(240, 244, 255))
strip.save(sys.argv[1])
PY
	ffmpeg -y -loglevel error -framerate 30 -i "$work/frames/$1_%05d.png" \
		-framerate 30 -i "$work/frames/$2_%05d.png" -loop 1 -framerate 30 -i "$work/label.png" \
		-filter_complex "[0:v][1:v]hstack[pair];[2:v][pair]vstack=shortest=1[v]" -map "[v]" \
		-c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart "$out/$5.mp4"
}

concept_art() {
	if [[ -n "${CONCEPT_ART:-}" ]]; then
		echo "$CONCEPT_ART"
		return
	fi
	local ref
	for ref in origin/docs/p4a6-art-reference HEAD; do
		if git -C "$REPO_ROOT" show "$ref:docs/art/reference/infantry-turnaround.png" \
			>"$work/concept.png" 2>/dev/null; then
			echo "$work/concept.png"
			return
		fi
	done
}

ensure_imported
if ((blender)); then
	echo "Turnarounds (Blender Cycles)"
	"$python" "$REPO_ROOT/tools/art/render_preview.py" --out "$raw" >/dev/null
fi
echo "Stills (1080x2316)"
capture stills 1080x2316 "$raw"
"$python" "$REPO_ROOT/tools/art/compose_previews.py" "$raw" "$out" --concept "$(concept_art)"

if ((video)); then
	echo "Videos (720x1280, rendered offline at 30 frames per second)"
	for clip in turntable run_r1 run_r2 actions growth army army_r1 army_r2; do
		capture "$clip" 720x1280 "$work/frames"
	done
	encode turntable video_1_R2_turntable
	encode_pair run_r1 run_r2 "R1 Standard" "R2 Standard" video_2_R1_R2_run
	encode actions video_3_R2_carry_shoot_hit
	encode growth video_4_R2_growth_1_to_300
	encode army video_5_R2_army_300
	encode_pair army_r1 army_r2 "R1 Standard x300" "R2 Standard x300" video_6_R1_R2_army_300
fi
ls -1 "$out" | grep -v '^raw$'
