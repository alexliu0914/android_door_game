#!/usr/bin/env bash
# Self-test for tools/check_layers.sh: a fixture with one violation per rule must be reported
# exactly as listed in expected.txt, and a clean fixture that mentions the same names in
# allowed ways must pass.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
check="$here/../check_layers.sh"
fixtures="$here/check_layers"
failed=0

set +e
actual="$("$check" "$fixtures/violating" 2>/dev/null)"
status=$?
set -e
if ((status != 1)); then
	echo "FAIL: violating fixture exited $status, expected 1"
	failed=1
fi
if ! diff <(sort <<<"$actual") <(sort "$fixtures/violating/expected.txt"); then
	echo "FAIL: violations differ from expected.txt (< actual, > expected)"
	failed=1
fi

if ! clean_output="$("$check" "$fixtures/clean" 2>&1)"; then
	echo "FAIL: clean fixture reported violations:"
	echo "$clean_output"
	failed=1
fi

if ((failed)); then
	exit 1
fi
echo "test_check_layers: ok ($(wc -l <"$fixtures/violating/expected.txt") expected violations caught, clean fixture passes)"
