#!/usr/bin/env bash
# CLAUDE.md section 4: no GDScript file over 400 lines, no function over 50 lines. gdlint has no
# rule for either, so they slipped through before. Usage: tools/check_sizes.sh [dir ...]
# (default: src tests). Prints one line per violation and exits 1 if there is any.
set -euo pipefail
cd "$(dirname "$0")/.."
if (($# == 0)); then
	set -- src tests
fi
python3 - "$@" <<'PY'
import pathlib, re, sys

MAX_FILE, MAX_FUNC = 400, 50
func_re = re.compile(r"^(\t*)(static )?func (\w+)")


def indent(line):
    return len(line) - len(line.lstrip("\t"))


problems = []
for root in sys.argv[1:]:
    for path in sorted(pathlib.Path(root).rglob("*.gd")):
        lines = path.read_text(encoding="utf-8").split("\n")
        count = len(lines) - (1 if lines and lines[-1] == "" else 0)
        if count > MAX_FILE:
            problems.append(f"{path}: {count} lines (max {MAX_FILE})")
        for i, line in enumerate(lines):
            m = func_re.match(line)
            if not m:
                continue
            depth = len(m.group(1))
            # The signature may be wrapped over several lines (gdformat puts the closing
            # ") -> T:" back at the function's own indent); it ends at the first line ending ":".
            h = i
            while h < len(lines) - 1 and not lines[h].split("#")[0].rstrip().endswith(":"):
                h += 1
            # The body is every line after it that is blank or indented deeper than the func.
            j, last = h + 1, h
            while j < len(lines) and (lines[j].strip() == "" or indent(lines[j]) > depth):
                if lines[j].strip():
                    last = j
                j += 1
            length = last - i + 1
            if length > MAX_FUNC:
                problems.append(f"{path}:{i + 1}: func {m.group(3)} is {length} lines (max {MAX_FUNC})")
for p in problems:
    print(p)
if problems:
    sys.exit(1)
print("check_sizes: ok")
PY
