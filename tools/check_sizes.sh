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
func_re = re.compile(r"^(static )?func (\w+)")
problems = []
for root in sys.argv[1:]:
    for path in sorted(pathlib.Path(root).rglob("*.gd")):
        lines = path.read_text(encoding="utf-8").split("\n")
        count = len(lines) - (1 if lines and lines[-1] == "" else 0)
        if count > MAX_FILE:
            problems.append(f"{path}: {count} lines (max {MAX_FILE})")
        i = 0
        while i < len(lines):
            m = func_re.match(lines[i])
            if not m:
                i += 1
                continue
            # A function runs from its signature to its last indented, non-blank line.
            j, last = i + 1, i
            while j < len(lines) and (lines[j] == "" or lines[j][0] in "\t "):
                if lines[j].strip():
                    last = j
                j += 1
            length = last - i + 1
            if length > MAX_FUNC:
                problems.append(f"{path}:{i + 1}: func {m.group(2)} is {length} lines (max {MAX_FUNC})")
            i = j
for p in problems:
    print(p)
if problems:
    sys.exit(1)
print("check_sizes: ok")
PY
