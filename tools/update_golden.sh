#!/usr/bin/env bash
# Rewrites tests/golden/p1.json from the current code and data (TEST_PLAN.md 3.3).
# Only run this after understanding why a hash changed, and say which behaviour changed in
# the commit message. The baseline is defined on Linux x86_64 (ARCHITECTURE.md 4.8).
#
# Usage: tools/update_golden.sh [--random-mode]
#   --random-mode  rewrites tests/golden/random_mode.json instead: only for a decision to change the
#                  random mode itself (DECISIONS.md D36), never to make work on fixed levels pass
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

what="--write"
if [[ "${1:-}" == "--random-mode" ]]; then
	what="--write-random-mode"
fi
"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/debug/golden_cli.gd -- "$what" |
	grep '^golden:'
git -C "$REPO_ROOT" --no-pager diff --stat -- tests/golden/ || true
