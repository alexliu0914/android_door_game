#!/usr/bin/env python3
"""Reserve at the boss's arrival (P4-A3 follow-up, GAME_BALANCE.md 16.11). Read-only.

Reads `tools/playtest.sh --raw` outputs and prints, per bot, the distribution of the reserve when
the boss arrived and, per reserve band, how the boss fight went.

  reserve_report.py RUNS.txt [RUNS.txt ...]   (files are merged)
"""
import json
import sys

BANDS = ((0, 0, "0"), (1, 100, "1～100"), (101, 300, "101～300"), (301, 500, "301～500"),
         (501, 1000, "501～1000"), (1001, 10 ** 9, "1000 以上"))


def load(paths):
    runs = []
    for path in paths:
        with open(path) as f:
            runs += [json.loads(line) for line in f if line.startswith("{")]
    return runs


def q(values, p):
    v = sorted(values)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p
    lo = int(k)
    hi = min(lo + 1, len(v) - 1)
    return v[lo] + (v[hi] - v[lo]) * (k - lo)


def fmt(x, digits=1):
    return "-" if x != x else f"{x:.{digits}f}"


def pct(n, d):
    return f"{100.0 * n / d:.1f}%" if d else "-"


def report(runs):
    for bot in sorted({r["bot"] for r in runs}):
        reached = [r for r in runs if r["bot"] == bot and r["boss_power"] >= 0]
        reserve = [r["army_boss"]["reserve"] for r in reached]
        field = [r["army_boss"]["field"] for r in reached]
        print(f"\n### {bot}（{len([r for r in runs if r['bot'] == bot])} 局，進入 Boss 戰 {len(reached)} 局）\n")
        if not reached:
            # Valid output (BotRunner records boss_power -1): a short batch or --max-seconds.
            print("沒有任何一局進入 Boss 戰，無預備隊統計。")
            continue
        print("| 預備隊 | P50 | P75 | P90 | P95 | 最大 | > 500 | > 1000 |")
        print("| --- | --- | --- | --- | --- | --- | --- | --- |")
        print("| 人數 | " + " | ".join(fmt(q(reserve, p), 0) for p in (.5, .75, .9, .95))
              + f" | {max(reserve)} | {pct(sum(x > 500 for x in reserve), len(reserve))}"
              f" | {pct(sum(x > 1000 for x in reserve), len(reserve))} |")
        print(f"\n場上人數（Boss 登場）P50 {fmt(q(field, .5), 0)}；場上滿 300 的局 "
              f"{pct(sum(f >= 300 for f in field), len(field))}。\n")
        print("| 預備隊分組 | 局數 | 占比 | Boss 戰勝率 | Boss 戰 中位／P90（秒） | 攻擊次數 中位 | "
              "結算剩餘兵力 中位（勝） | Boss 登場戰力 中位 |")
        print("| --- | --- | --- | --- | --- | --- | --- | --- |")
        for lo, hi, name in BANDS:
            g = [r for r in reached if lo <= r["army_boss"]["reserve"] <= hi]
            if not g:
                print(f"| {name} | 0 | - | - | - | - | - | - |")
                continue
            secs = [r["boss_seconds"] for r in g]
            wins = [r for r in g if r["won"]]
            left = [r["end_soldiers"] for r in wins if "end_soldiers" in r]
            print(f"| {name} | {len(g)} | {pct(len(g), len(reached))} | {pct(len(wins), len(g))} | "
                  f"{fmt(q(secs, .5))} / {fmt(q(secs, .9))} | {fmt(q([r['boss_attacks'] for r in g], .5), 0)} | "
                  f"{fmt(q(left, .5), 0)} | {fmt(q([r['boss_power'] for r in g], .5), 0)} |")


if __name__ == "__main__":
    report(load(sys.argv[1:]))
