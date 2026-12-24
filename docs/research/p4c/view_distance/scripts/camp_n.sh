#!/bin/bash
# Occupancy of the redesigned levels: final rules for the bots, old rules for "nobody shoots".
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot; cd $S/camp_n
timeout 900 $G --headless --path . --script res://src/lab/camp_n_cli.gd -- --ahead=40,50,60 --play=skilled+,planner,greedy,none \
 --levels=lab/levels/n1.json,lab/levels/n2.json,lab/levels/n3.json,lab/levels/n4.json,lab/levels/n5.json \
 '--rules={"reward":"safe","obstacle":"ram","ram_cap":0.15,"hazard":"ram","miss":true,"goal":"strict","full":"count"}' > $S/data/n_peaks.log 2>&1
grep "^occ: " $S/data/n_peaks.log > $S/data/n_peaks.jsonl; wc -l $S/data/n_peaks.jsonl
