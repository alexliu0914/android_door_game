#!/usr/bin/env bash
# The whole GUT suite in parallel Godot processes, one per group of test folders, for quick checks
# while working. tools/check.sh still runs tools/test.sh, the one CI uses.
#
# Usage: tools/test_shards.sh
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
shards=("sim data" "view" "debug meta" "prototypes")
pids=()
for k in "${!shards[@]}"; do
	dirs=""
	for dir in ${shards[$k]}; do dirs+="${dirs:+,}res://tests/$dir/"; done
	"$GODOT_BIN" --headless --path "$REPO_ROOT" -s addons/gut/gut_cmdln.gd -gconfig= -gdir="$dirs" \
		-ginclude_subdirs -gexit >"$work/$k.log" 2>&1 &
	pids+=($!)
done
status=0
for k in "${!pids[@]}"; do
	ok=1
	wait "${pids[$k]}" || ok=0
	grep -qE 'SCRIPT ERROR|Parse Error|Failed to load script' "$work/$k.log" && ok=0
	summary="$(grep -E '^(Tests|Passing Tests|Failing Tests) ' "$work/$k.log" | tr -s ' ' | tr '\n' ';' || true)"
	echo "${shards[$k]}: $summary"
	if ((!ok)); then
		status=1
		grep -E -B1 -A2 'Failed\]|SCRIPT ERROR|Parse Error' "$work/$k.log" | head -60
	fi
done
exit $status
