#!/usr/bin/env bash
# Rewrites tests/golden/p1.json and tests/golden/random_mode.json from the current code and data (TEST_PLAN.md 3.3).
# Only run this after understanding why a hash changed, and say which behaviour changed in
# the commit message. The baseline is defined on Linux x86_64 (ARCHITECTURE.md 4.8).
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/debug/golden_cli.gd -- --write |
	grep '^golden:'
git -C "$REPO_ROOT" --no-pager diff --stat -- tests/golden/ || true
