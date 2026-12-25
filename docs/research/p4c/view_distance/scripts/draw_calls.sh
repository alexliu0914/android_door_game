#!/bin/bash
# Draw calls of the real scene along c1, c3 and c5, rows from 40 and from 60 m, and of a full scene.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot; cd $S/camp60
count() { timeout 900 xvfb-run -a -s "-screen 0 1200x2500x24" $G --path . --resolution 270x579 --fixed-fps 60 --script res://src/lab/shot_cli.gd -- "$@" 2>&1 | grep "calls: " | sed 's/calls: //'; }
H="level,ahead,distance,barrels,gates,spikes,enemies,draw_calls,primitives"
echo $H > $S/data/draw_calls_full.csv; count level=full32 ahead=60 calls=2 | head -12 >> $S/data/draw_calls_full.csv
echo $H > $S/data/draw_calls.csv
for l in c1 c3 c5; do for a in 40 60; do count level=$l ahead=$a calls=4 >> $S/data/draw_calls.csv; done; done
echo finished
