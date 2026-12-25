#!/bin/bash
# Random mode, step by step: untouched copy (repo) against (1) the prototype after playing c1-c5 with
# rows from 60 m in the same process, (2) a copy with bigger stores 48/36/12 and longer grids.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot
SEEDS=1,2,3,106,143,632,3107787609,3155835908; BOTS=greedy,mediocre
cd $S/repo && timeout 600 $G --headless --path . --script res://src/debug/trace_cli.gd -- --out=/tmp/ref_$$.txt --seeds=$SEEDS --bots=$BOTS | grep trace: > $S/data/proof_ref.txt
cd $S/camp60 && timeout 900 $G --headless --path . --script res://src/lab/proof_cli.gd -- /tmp/camp_$$.txt $SEEDS $BOTS | grep proof: > $S/data/proof_camp60.txt
cd $S/repo_cap && timeout 600 $G --headless --path . --script res://src/debug/trace_cli.gd -- --out=/tmp/cap_$$.txt --seeds=$SEEDS --bots=$BOTS | grep trace: > $S/data/proof_cap.txt
{ wc -l < /tmp/ref_$$.txt; sha256sum /tmp/ref_$$.txt /tmp/camp_$$.txt /tmp/cap_$$.txt
cmp /tmp/ref_$$.txt /tmp/camp_$$.txt && echo "camp60 after c1-c5 at 60 m: identical"
cmp /tmp/ref_$$.txt /tmp/cap_$$.txt && echo "stores 48/36/12 + grids to -69: identical"; } 2>&1 | tee $S/data/proof_result.txt
gzip -c /tmp/ref_$$.txt > $S/data/random_trace_ref.txt.gz; rm /tmp/ref_$$.txt /tmp/camp_$$.txt /tmp/cap_$$.txt
