#!/bin/bash
# Three processes, six rounds each, every configuration in every round; then the two heaviest levels.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot
cd $S/repo_cap; uptime > $S/data/bench_load.txt
for p in 1 2 3; do timeout 1500 $G --headless --path . --script res://src/debug/bench60_cli.gd -- --rounds=6 --steps=240 --warmup=60 --out=$S/data/bench_p$p.csv | grep bench60 >> $S/data/bench_load.txt; uptime >> $S/data/bench_load.txt; done
cd $S/camp60; timeout 1500 $G --headless --path . --script res://src/lab/level_time_cli.gd -- rounds=6 out=$S/data/level_time.csv; uptime >> $S/data/bench_load.txt
cd $S/repo_cap; for p in 1 2 3; do timeout 1500 $G --headless --path . --script res://src/debug/bench60_clean_cli.gd -- --rounds=6 --steps=240 --warmup=60 --out=$S/data/clean_p$p.csv | grep bench60 >> $S/data/bench_load.txt; uptime >> $S/data/bench_load.txt; done
