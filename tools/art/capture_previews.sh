#!/usr/bin/env bash
# Renders every P4-A6.0 review picture and both videos from the committed models.
#
# Usage: tools/art/capture_previews.sh [--no-blender] [--no-video] [output_dir]
#   --no-blender  skip the three Cycles views (01-03), which need bpy (tools/art/requirements.txt)
#   --no-video    skip the two MP4s, which need ffmpeg
#   default output: build/art_preview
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
mkdir -p "$raw"
# Without this Godot imports the pictures as textures and the game's APK would pack them.
touch "$out/.gdignore"

# capture <plan> <WxH> <dir>
capture() {
	local plan="$1" size="$2" dir="$3" log runner=()
	log="$(mktemp)"
	if [[ -z "${DISPLAY:-}" ]]; then
		runner=(xvfb-run -a -s "-screen 0 ${size}x24")
	fi
	"${runner[@]}" "$GODOT_BIN" --path "$REPO_ROOT" --rendering-driver opengl3 \
		--resolution "$size" --fixed-fps 30 -s prototypes/infantry/capture_cli.gd -- \
		--out "$dir" --plan "$REPO_ROOT/tools/art/plans/$plan" >"$log" 2>&1 || {
		cat "$log" >&2
		exit 1
	}
	# A shader that fails to compile still lets the run finish, drawing nothing.
	if grep -E 'SHADER ERROR|SCRIPT ERROR|Parse Error' "$log" >&2; then
		echo "capture_previews: errors in the Godot output above" >&2
		exit 1
	fi
	rm -f "$log"
}

ensure_imported
if ((blender)); then
	"$python" "$REPO_ROOT/tools/art/render_preview.py" --out "$out" >/dev/null
fi
echo "Stills (1080x2316)"
capture stills.json 1080x2316 "$raw"
"$python" "$REPO_ROOT/tools/art/compose_previews.py" "$raw" "$out"

if ((video)); then
	for clip in single army; do
		echo "Video: $clip (720x1544, rendered offline at 30 frames per second)"
		frames="$out/frames_$clip"
		rm -rf "$frames"
		capture "video_$clip.json" 720x1544 "$frames"
		ffmpeg -y -loglevel error -framerate 30 -i "$frames/${clip}_%05d.png" \
			-c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart "$out/video_$clip.mp4"
		rm -rf "$frames"
	done
fi
ls -1 "$out" | grep -v '^raw$'
