#!/usr/bin/env bash
# Simulation benchmark (TEST_PLAN.md 5.2): runs the stress scenario (data/battle.json "stress")
# headlessly and prints the median and P95 time per sim step. Desktop numbers are only for
# comparing a change against the previous commit; phone numbers come from the release APK.
#
# Usage: tools/bench.sh [--steps N] [--warmup N]   (defaults 600 and 60)
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

args=()
while [[ $# -gt 0 ]]; do
	case "$1" in
	--steps) args+=("--steps=$2"); shift 2 ;;
	--warmup) args+=("--warmup=$2"); shift 2 ;;
	*) echo "usage: tools/bench.sh [--steps N] [--warmup N]" >&2; exit 2 ;;
	esac
done
"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/debug/bench_cli.gd -- "${args[@]}" |
	grep '^bench:'
