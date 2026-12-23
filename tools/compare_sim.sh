#!/usr/bin/env bash
# Proves that the simulation did not change since another version: plays the same bot runs in this
# checkout and in a checkout of that version, and compares SimWorld.state_hash() and every event
# after every step (src/debug/trace_cli.gd). Prints a Markdown table with the first differing step
# of each run. It covers src/sim, src/data, data/ and the bots, run headless; view/, ui/ and app/
# do not take part, so it says nothing about the input they send.
#
# Usage: tools/compare_sim.sh [--ref COMMIT] [--ref-dir DIR] [--seeds a,b,c] [--bots a,b]
#                             [--level ID] [--max-seconds S] [--jobs N] [--keep DIR]
#   --ref      version to compare with (default: v0.1.7, commit 100bdc2). It gets a temporary git
#              worktree, imported (about 10 s) and removed afterwards.
#   --ref-dir  use this checkout of the other version instead. trace_cli.gd is copied into it and
#              it is imported if needed; it is never deleted. With --ref, its HEAD must match.
#   --seeds    any uint32 (default 106,143,632,3107787609,3155835908)
#   --bots     default greedy,mediocre,greedy-nododge,mediocre-nododge
#   --jobs     Godot processes at a time (default: all cores)
#   --keep     write the step-by-step traces to this directory instead of deleting them
# Exit code: 0 identical, 1 any difference, 2 the comparison could not be made.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

V017=100bdc237e6854e3220a3aa49058bd27455885db
ref=""
ref_dir=""
keep=""
seeds="106,143,632,3107787609,3155835908"
bots="greedy,mediocre,greedy-nododge,mediocre-nododge"
level="level_1"
max_seconds=600
jobs="$(nproc 2>/dev/null || echo 2)"
die() {
	echo "compare_sim: $1" >&2
	exit 2
}
usage() {
	sed -n '/^# Usage/,/^# Exit/s/^# \{0,1\}//p' "$0" >&2
	exit 2
}
while [[ $# -gt 0 ]]; do
	[[ $# -ge 2 ]] || usage
	case "$1" in
	--ref) ref="$2" ;;
	--ref-dir) ref_dir="$2" ;;
	--seeds) seeds="$2" ;;
	--bots) bots="$2" ;;
	--level) level="$2" ;;
	--max-seconds) max_seconds="$2" ;;
	--jobs) jobs="$2" ;;
	--keep) keep="$2" ;;
	*) usage ;;
	esac
	shift 2
done
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || usage
require_godot

commit=""
if [[ -n "$ref" || -z "$ref_dir" ]]; then
	commit="$(git -C "$REPO_ROOT" rev-parse --verify --quiet "${ref:-$V017}^{commit}")" ||
		die "no commit '${ref:-$V017}' here (a shallow clone needs git fetch --unshallow)"
fi

work="$(mktemp -d)"
made_worktree=0
cleanup() {
	# timeout and Ctrl-C signal the whole process group, git included: finish removing.
	trap '' INT TERM HUP
	if ((made_worktree)); then
		git -C "$REPO_ROOT" worktree remove --force "$work/ref" || true
	fi
	rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 2' INT TERM HUP

if [[ -z "$ref_dir" ]]; then
	ref_dir="$work/ref"
	# Set first: an interrupted "worktree add" also leaves something to remove.
	made_worktree=1
	git -C "$REPO_ROOT" worktree add --quiet --detach "$ref_dir" "$commit" >&2
else
	[[ -f "$ref_dir/project.godot" ]] || die "$ref_dir holds no Godot project"
	ref_dir="$(cd "$ref_dir" && pwd -P)"
	[[ "$ref_dir" != "$(cd "$REPO_ROOT" && pwd -P)" ]] || die "--ref-dir is this checkout itself"
	if [[ -n "$commit" && "$(git -C "$ref_dir" rev-parse HEAD 2>/dev/null)" != "$commit" ]]; then
		die "$ref_dir is not at $commit"
	fi
fi

echo "compare_sim: importing both projects if needed" >&2
ensure_imported
(
	REPO_ROOT="$ref_dir"
	ensure_imported
)
trace=src/debug/trace_cli.gd
cmp -s "$REPO_ROOT/$trace" "$ref_dir/$trace" || cp "$REPO_ROOT/$trace" "$ref_dir/$trace"

traces="${keep:-$work/traces}"
mkdir -p "$traces"
python3 "$REPO_ROOT/tools/lib/compare_sim.py" --godot "$GODOT_BIN" --current "$REPO_ROOT" \
	--ref "$ref_dir" --out "$traces" --seeds "$seeds" --bots "$bots" --level "$level" \
	--max-seconds "$max_seconds" --jobs "$jobs"
