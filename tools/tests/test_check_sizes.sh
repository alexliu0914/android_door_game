#!/usr/bin/env bash
# Self-test for tools/check_sizes.sh: a 51-line function and a 401-line file must be reported,
# a 50-line function in a 400-line file must pass.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
check="$here/../check_sizes.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

write_func() { # file, body lines (the function is body + 1 lines), padding lines after it
	{
		echo "static func f() -> void:"
		for ((k = 0; k < $2; k++)); do echo "	pass"; done
		for ((k = 0; k < $3; k++)); do echo "# pad"; done
	} >"$1"
}

mkdir "$tmp/ok" "$tmp/bad"
write_func "$tmp/ok/fits.gd" 49 350
write_func "$tmp/bad/long_func.gd" 50 0
write_func "$tmp/bad/long_file.gd" 10 390
failed=0
if ! "$check" "$tmp/ok" >/dev/null; then
	echo "FAIL: a 50-line function in a 400-line file was reported"
	failed=1
fi
set +e
out="$("$check" "$tmp/bad")"
status=$?
set -e
if ((status != 1)); then
	echo "FAIL: bad fixtures exited $status, expected 1"
	failed=1
fi
grep -q "long_func.gd:1: func f is 51 lines" <<<"$out" || { echo "FAIL: long function not reported"; failed=1; }
grep -q "long_file.gd: 401 lines" <<<"$out" || { echo "FAIL: long file not reported"; failed=1; }
if ((failed)); then
	echo "$out"
	exit 1
fi
echo "test_check_sizes: ok (51-line function and 401-line file caught, limits themselves pass)"
