#!/usr/bin/env bash
# Self-test for tools/check_sizes.sh: a 51-line function, a 401-line file, a function whose
# signature gdformat wrapped over several lines and an inner class method must be reported; the
# same shapes within the limits must pass.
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

write_wrapped() { # file, body lines: a signature gdformat wrapped over 4 lines
	{
		printf 'static func w(\n\ta: int,\n\tb: int\n) -> void:\n'
		for ((k = 0; k < $2; k++)); do echo "	pass"; done
	} >"$1"
}

write_inner() { # file, body lines: a method of an inner class (indented one level)
	{
		printf 'class Inner:\n\textends RefCounted\n\n\tfunc m() -> void:\n'
		for ((k = 0; k < $2; k++)); do echo "		pass"; done
	} >"$1"
}

mkdir "$tmp/ok" "$tmp/bad"
write_func "$tmp/ok/fits.gd" 49 350
write_wrapped "$tmp/ok/wrapped_fits.gd" 46
write_inner "$tmp/ok/inner_fits.gd" 49
write_func "$tmp/bad/long_func.gd" 50 0
write_func "$tmp/bad/long_file.gd" 10 390
write_wrapped "$tmp/bad/wrapped.gd" 80
write_inner "$tmp/bad/inner.gd" 60
failed=0
if ! ok_out="$("$check" "$tmp/ok")"; then
	echo "FAIL: shapes within the limits were reported:"
	echo "$ok_out"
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
grep -q "wrapped.gd:1: func w is 84 lines" <<<"$out" || {
	echo "FAIL: function with a wrapped signature not reported"
	failed=1
}
grep -q "inner.gd:4: func m is 61 lines" <<<"$out" || {
	echo "FAIL: inner class method not reported"
	failed=1
}
if ((failed)); then
	echo "$out"
	exit 1
fi
echo "test_check_sizes: ok (long function, file, wrapped signature and inner method caught)"
