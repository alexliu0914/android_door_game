#!/usr/bin/env bash
# Runs the GUT unit tests headlessly. Extra arguments are passed to GUT, for example
#   tools/test.sh -gselect=test_input_adapter
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

set +e
"$GODOT_BIN" --headless --path "$REPO_ROOT" -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json "$@" 2>&1 \
	| tee "$log"
status=${PIPESTATUS[0]}
set -e

# GUT skips a test script that fails to parse and still reports success, so a broken test
# file would silently stop running. Treat any script error as a failure.
if grep -qE 'SCRIPT ERROR|Parse Error|Failed to load script' "$log"; then
	echo "test.sh: script errors found in the output above" >&2
	exit 1
fi
exit "$status"
