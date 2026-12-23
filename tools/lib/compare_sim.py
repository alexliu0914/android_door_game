#!/usr/bin/env python3
"""Runs src/debug/trace_cli.gd in two checkouts and compares the traces step by step.

Called by tools/compare_sim.sh, which prepares both checkouts. Exit code: 0 identical, 1 any
difference, 2 the comparison could not be made.
"""
import argparse
import hashlib
import json
import pathlib
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

STEPS_PER_SECOND = 60
SIDES = ("ref", "current")
# Everything a trace depends on besides the engine.
SIM_FILES = ("src/sim", "src/data", "src/debug/bot", "data", "project.godot")


class CompareError(Exception):
    pass


def fingerprint(root):
    """Relative path -> SHA-1 of every file the traces depend on."""
    files = {}
    for top in SIM_FILES:
        path = root / top
        for f in sorted(path.rglob("*")) if path.is_dir() else [path]:
            if f.is_file() and f.suffix != ".uid":
                files[str(f.relative_to(root))] = hashlib.sha1(f.read_bytes()).hexdigest()
    return files


def changed(a, b):
    return sorted(name for name in a.keys() | b.keys() if a.get(name) != b.get(name))


def label(root):
    """The commit of a checkout, and whether the files the traces depend on differ from it."""
    def git(*command):
        # No optional locks: other people may be using git in the same checkout.
        return subprocess.run(["git", "--no-optional-locks", "-C", str(root), *command],
                              capture_output=True, text=True, check=False).stdout.strip()

    dirty = git("status", "--porcelain", "--", *SIM_FILES)
    commit = git("rev-parse", "--short", "HEAD") or "no commit"
    return commit + (" + local changes" if dirty else "")


def play(args, side, bot, seed):
    """One run in its own Godot process: its summary, its trace lines and the seconds it took."""
    out = (args.out / f"{side}-{bot}-{seed}.txt").resolve()
    # A trace left by an earlier --keep must not stand in for a run that failed.
    out.unlink(missing_ok=True)
    command = [
        args.godot, "--headless", "--path", str(getattr(args, side)),
        "--script", "res://src/debug/trace_cli.gd", "--",
        f"--out={out}", f"--seeds={seed}", f"--bots={bot}", f"--level={args.level}",
        f"--max-seconds={args.max_seconds}",
    ]
    start = time.monotonic()
    done = subprocess.run(command, capture_output=True, text=True, check=False)
    took = time.monotonic() - start
    found = [line[7:] for line in done.stdout.splitlines() if line.startswith("trace: ")]
    name = f"{side} {bot} {seed}"
    # Godot exits with 0 after some script errors, so what it printed decides.
    if done.returncode != 0 or len(found) != 1 or "SCRIPT ERROR" in done.stderr:
        raise CompareError(f"{name}: Godot failed ({done.returncode})\n{done.stdout}{done.stderr}")
    summary = json.loads(found[0])
    lines = out.read_text().splitlines()[1:]
    if len(lines) != int(summary["steps"]) + 1:
        raise CompareError(f"{name}: {len(lines)} trace lines for {summary['steps']} steps")
    print(f"compare_sim: {name}: {took:.1f} s", file=sys.stderr)
    return summary, lines, took


def first_difference(ref, current):
    """(step, what differs) of the first differing line, or None."""
    for a, b in zip(ref, current):
        if a != b:
            step, *before = a.split()
            _, *after = b.split()
            names = ("state", "events")
            what = [n for n, x, y in zip(names, before, after) if x != y]
            return int(step), " and ".join(what)
    if len(ref) != len(current):
        return min(len(ref), len(current)), "one side ended"
    return None


def show(ref, current, text):
    a, b = text(ref), text(current)
    return a if a == b else f"{a} → {b}"


def table_row(ref, current, verdict):
    def cell(text):
        return show(ref, current, text)

    def arrival(s):
        if s["boss_at"] < 0:
            return "never"
        return (f"{s['boss_at']:.2f} s, {s['boss_soldiers']:.0f} "
                f"({s['boss_field']:.0f} + {s['boss_reserve']:.0f}), tier {s['boss_tier']:.0f}")

    def attacks(s):
        return (f"{s['boss_attacks_hurt']:.0f} / {s['boss_attacks_landed']:.0f} / "
                f"{s['boss_attacks_started']:.0f}")

    def ending(s):
        return "won" if s["won"] else "lost" if s["ended"] else "cut off"

    cells = [
        f"{ref['seed']:.0f}", ref["bot"], cell(ending), cell(lambda s: f"{s['steps']:.0f}"),
        cell(arrival), cell(attacks), cell(lambda s: f"{s['casualties']:.0f}"),
        cell(lambda s: f"{s['rescues']:.0f}"), cell(lambda s: f"{s['end_reserve']:.0f}"),
        cell(lambda s: f"`{s['final_hash']}`"), cell(lambda s: f"`{s['digest']}`"), verdict,
    ]
    return "| " + " | ".join(cells) + " |"


def report(runs, results):
    """Prints the table and returns how many runs differ."""
    print("| Seed | Bot | Result | Steps | Boss arrival: time, soldiers (field + reserve), weapon "
          "| Boss attacks hurt / landed / started | Casualties | Rescues | Reserve at end "
          "| Final hash | Digest of all steps | Step by step |")
    print("|" + " --- |" * 12)
    different = 0
    for bot, seed in runs:
        ref, ref_lines, _ = results["ref", bot, seed]
        current, lines, _ = results["current", bot, seed]
        found = first_difference(ref_lines, lines)
        verdict = "identical"
        if found:
            step, what = found
            verdict = f"**differs from step {step}** ({step / STEPS_PER_SECOND:.2f} s): {what}"
        elif ref != current:
            keys = [k for k in ref if ref[k] != current.get(k)]
            verdict = f"**summary differs**: {', '.join(keys)}"
        different += verdict != "identical"
        print(table_row(ref, current, verdict))
    return different


def compare(args):
    before = {side: fingerprint(getattr(args, side)) for side in SIDES}
    # dict.fromkeys: a seed given twice would have two processes write the same file.
    runs = [(bot, seed) for seed in dict.fromkeys(args.seeds.split(","))
            for bot in dict.fromkeys(args.bots.split(","))]
    start = time.monotonic()
    with ThreadPoolExecutor(args.jobs) as pool:
        jobs = {(side, *run): pool.submit(play, args, side, *run) for run in runs for side in SIDES}
        try:
            results = {key: job.result() for key, job in jobs.items()}
        except CompareError:
            pool.shutdown(cancel_futures=True)
            raise
    wall = time.monotonic() - start
    for side in SIDES:
        moved = changed(before[side], fingerprint(getattr(args, side)))
        if moved:
            raise CompareError(f"files of {side} changed during the runs, start again: {moved}")
    print(f"Reference {label(args.ref)}; current tree {label(args.current)}. "
          "A cell with → reads reference → current.\n")
    different = report(runs, results)
    files = changed(before["ref"], before["current"])
    steps = sum(int(results["current", *run][0]["steps"]) for run in runs)
    print(f"\ncompare_sim: {len(runs) - different} of {len(runs)} runs identical, {steps} steps in "
          f"the current tree; {wall:.0f} s with {args.jobs} jobs "
          f"({sum(r[2] for r in results.values()):.0f} s of Godot)")
    print(f"compare_sim: files that differ in {', '.join(SIM_FILES)}: {', '.join(files) or 'none'}")
    return 1 if different else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    for name in ("--current", "--ref", "--out"):
        parser.add_argument(name, required=True, type=pathlib.Path)
    for name in ("--seeds", "--bots", "--level", "--max-seconds"):
        parser.add_argument(name, required=True)
    parser.add_argument("--jobs", required=True, type=int)
    try:
        return compare(parser.parse_args())
    except CompareError as error:
        print(f"compare_sim: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
