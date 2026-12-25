#!/bin/bash
# Runs added after the review: projection against the picture, late rows of four seeds, the full scene
# with spread bullets, and the time of a random-mode step with and without the skip.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot
cd $S/repo; timeout 100 $G --headless --path . --script res://src/debug/fit_cli.gd > $S/data/fit.log 2>&1
{ echo "source,metres,foot_y,barrel_top_y,lane_edge_x"; grep "calc: " $S/data/fit.log | sed 's/calc: /formula,/'; } > $S/data/projection_check.csv
{ echo "height,soldiers,digit_mm,text,fits_up_to_m"; grep "far: " $S/data/fit.log | sed 's/far: //'; } > $S/data/fit_distance.csv
for seed in 539 576 65 310 436; do timeout 100 $G --headless --path . --script res://src/debug/late_row_cli.gd -- $seed | grep late: | sed "s/^late:/seed $seed:/"; done > $S/data/late_rows.txt
cd $S/camp60; timeout 300 xvfb-run -a -s "-screen 0 1200x2500x24" $G --path . --resolution 1080x2316 --fixed-fps 60 --script res://src/lab/shot_cli.gd -- level=c3 ahead=60 shot=93 out=$S/shots > $S/data/shot.log 2>&1
cd $S/repo_cap; { uptime; timeout 1200 $G --headless --path . --script res://src/debug/bench60_spread_cli.gd -- --rounds=6 --steps=240 --warmup=60 --out=$S/data/bench_spread.csv; uptime
timeout 900 $G --headless --path . --script res://src/debug/random_time_cli.gd; uptime; } > $S/data/review_bench.log 2>&1
echo done
