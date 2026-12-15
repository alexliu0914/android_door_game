#!/usr/bin/env bash
# Pre-commit gate (TEST_PLAN.md L0-L2): format, lint, sizes, layer rules, data, tests.
# Stops at the first failing step and exits non-zero.
set -euo pipefail
cd "$(dirname "$0")/.."

step() {
	echo
	echo "==> $1"
	shift
	if ! "$@"; then
		echo
		echo "check.sh: FAILED at step: $*" >&2
		exit 1
	fi
}

step "Format (gdformat --check)" gdformat --check .
step "Lint (gdlint)" gdlint .
step "File and function sizes self-test" tools/tests/test_check_sizes.sh
step "File and function sizes" tools/check_sizes.sh
step "Version consistency" tools/check_version.sh
step "Layer rules self-test" tools/tests/test_check_layers.sh
step "Layer rules" tools/check_layers.sh
step "Data validation" tools/validate_data.sh
step "Unit tests (GUT)" tools/test.sh

echo
echo "check.sh: all checks passed"
