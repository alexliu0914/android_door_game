#!/bin/bash
# Draw calls of a busy scene with and without the short-lived effects.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot
python3 $S/scripts/busy_level.py $S/camp60; cd $S/camp60
timeout 900 xvfb-run -a -s "-screen 0 1200x2500x24" $G --path . --resolution 270x579 --fixed-fps 60 --script res://src/lab/busy_cli.gd -- out=$S/data/draw_calls_effects.csv
