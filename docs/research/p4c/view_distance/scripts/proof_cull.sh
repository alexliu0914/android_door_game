#!/bin/bash
# Same comparison for "eaters further than any bullet gets are left out": digests against proof_ref.txt.
S="$(cd "$(dirname "$0")/.." && pwd)"; G=~/.cache/battle-evolution/godot/4.8-stable/godot; T=$S/repo_cull
rm -rf $T; cp -r $S/repo_cap $T; cd $T; sed -i 's/static var cull := false/static var cull := true/' src/sim/projectile_sim.gd
grep -n "static var cull" src/sim/projectile_sim.gd
timeout 900 $G --headless --path . --script res://src/debug/trace_cli.gd -- --out=/tmp/cull_$$.txt --seeds=1,2,3,106,143,632,3107787609,3155835908 --bots=greedy,mediocre | grep trace: > $S/data/proof_cull_runs.txt
{ sha256sum /tmp/cull_$$.txt; gunzip -c $S/data/random_trace_ref.txt.gz | cmp - /tmp/cull_$$.txt && echo "far eaters left out (+ stores 48/36/12, grids to -69): identical, $(($(wc -l < /tmp/cull_$$.txt)-16)) step states"; } | tee $S/data/proof_cull.txt; rm /tmp/cull_$$.txt
