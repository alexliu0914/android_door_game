#!/usr/bin/env bash
# Builds the R3 infantry master model and every R3 review picture and video.
#
#   tools/art/render_r3.sh [--quick] [--no-video] [output folder]
#
# Everything is an offline Blender Cycles render on the CPU. --quick uses fewer samples and
# smaller pictures, for a look at a change (about a quarter of the time).
# Needs: pip install -r tools/art/requirements.txt, and ffmpeg for the videos.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

samples=128
size=1600
video=1
out="build/art_r3"
for arg in "$@"; do
  case "$arg" in
    --quick) samples=48; size=1000 ;;
    --no-video) video=0 ;;
    *) out="$arg" ;;
  esac
done
python="${ART_PYTHON:-python3}"

"$python" tools/art/build_r3.py --out "$out"
# The R2 turnaround, for the R2 against R3 sheet.
"$python" tools/art/render_preview.py --sets r2 --out "$out/r2" --samples 64
"$python" tools/art/render_r3.py --out "$out" --samples "$samples" --size "$size"
"$python" tools/art/compose_r3.py --out "$out" --r2 "$out/r2"

if [[ "$video" == 1 ]]; then
  "$python" tools/art/render_r3.py --out "$out" --samples $((samples * 3 / 4)) --no-stills \
    --clips turntable,run,shoot
  encode() { # <clip> <loops> <output>
    ffmpeg -y -loglevel error -framerate 30 -i "$out/frames/$1/%04d.png" \
      -vf "loop=loop=$2:size=200:start=0,format=yuv420p" -c:v libx264 -crf 18 -r 30 "$out/$3"
  }
  encode turntable 1 video_R3_turntable_360.mp4
  encode run 11 video_R3_run.mp4
  encode shoot 9 video_R3_shoot.mp4
fi
echo "R3 output is in $out"
