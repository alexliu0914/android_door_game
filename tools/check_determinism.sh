#!/usr/bin/env bash
# Runs the golden scenarios in N separate Godot processes and checks that every run produces
# the hashes in tests/golden/p1.json (ROADMAP P1: "確定性測試連跑 20 次結果一致").
#
# Usage: tools/check_determinism.sh [runs]   (default 20)
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

runs="${1:-20}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0
for ((i = 1; i <= runs; i++)); do
	if ! "$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/debug/golden_cli.gd \
		-- --verify 2>&1 | grep '^golden:' >"$work/run-$i.txt"; then
		failed=$((failed + 1))
	fi
	printf 'run %2d: %s\n' "$i" "$(awk '{print $2"="$5" ("$3")"}' "$work/run-$i.txt" | tr '\n' ' ')"
done
distinct="$(cat "$work"/run-*.txt | sort -u | wc -l)"
scenarios="$(wc -l <"$work/run-1.txt")"
echo "check_determinism: $runs runs, $scenarios scenarios, $distinct distinct result line(s)"
if ((failed > 0 || distinct != scenarios)); then
	echo "check_determinism: FAILED ($failed run(s) differ from tests/golden/p1.json)" >&2
	exit 1
fi
echo "check_determinism: ok, every run matches tests/golden/p1.json"
