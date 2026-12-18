#!/usr/bin/env bash
# Headless bot playtest (TEST_PLAN.md section 4, GAME_BALANCE.md section 9): plays a level with
# the greedy and mediocre bots over a range of seeds and prints, per bot, the win rate, clear
# time, power and soldiers when the boss arrived, and when losing runs died. Seeds are split
# across parallel Godot processes. Bot numbers are a guide, not a verdict on fun.
#
# Usage: tools/playtest.sh --level <id> --seeds <n> [--first-seed N] [--bots greedy,mediocre]
#                          [--jobs N] [--max-seconds S] [--data DIR] [--raw]
#   --data  play on a copy of data/ (absolute path) to try balance changes before editing data/
#   --raw   also print every run's JSON line
#   --bots  greedy, mediocre, or either with -nododge (never dodges warned boss attacks, P4-A4 control)
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

level=""
seeds=""
first=1
bots="greedy,mediocre"
jobs="$(nproc 2>/dev/null || echo 2)"
max_seconds=600
data_dir="res://data"
raw=0
usage() {
	echo "usage: tools/playtest.sh --level <id> --seeds <n> [--first-seed N] [--bots a,b] [--jobs N] [--max-seconds S] [--data DIR] [--raw]" >&2
	exit 2
}
while [[ $# -gt 0 ]]; do
	case "$1" in
	--level) level="$2"; shift 2 ;;
	--seeds) seeds="$2"; shift 2 ;;
	--first-seed) first="$2"; shift 2 ;;
	--bots) bots="$2"; shift 2 ;;
	--jobs) jobs="$2"; shift 2 ;;
	--max-seconds) max_seconds="$2"; shift 2 ;;
	--data) data_dir="$2"; shift 2 ;;
	--raw) raw=1; shift ;;
	*) usage ;;
	esac
done
[[ -n "$level" && "$seeds" =~ ^[0-9]+$ && "$seeds" -ge 1 && "$jobs" =~ ^[0-9]+$ && "$jobs" -ge 1 ]] || usage

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
per_job=$(((seeds + jobs - 1) / jobs))
pids=()
for ((j = 0; j < jobs; j++)); do
	start=$((first + j * per_job))
	count=$((seeds - j * per_job))
	((count > per_job)) && count=$per_job
	((count <= 0)) && break
	"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/debug/playtest_cli.gd -- \
		--level="$level" --seeds="$count" --first-seed="$start" --bots="$bots" \
		--max-seconds="$max_seconds" --data="$data_dir" >"$work/job-$j.txt" 2>"$work/job-$j.err" &
	pids+=($!)
done
failed=0
for pid in "${pids[@]}"; do
	wait "$pid" || failed=1
done
if ((failed)); then
	cat "$work"/job-*.err >&2
	echo "playtest: a Godot process failed" >&2
	exit 1
fi
grep -h '^playtest: ' "$work"/job-*.txt | sed 's/^playtest: //' >"$work/runs.jsonl"
if ((raw)); then
	cat "$work/runs.jsonl"
fi
python3 "$REPO_ROOT/tools/lib/playtest_summary.py" "$work/runs.jsonl"
