"""Summarises tools/playtest.sh runs (one JSON object per line) per bot."""

import json
import statistics
import sys


def quantiles(values):
    if not values:
        return "-"
    values = sorted(values)
    if len(values) == 1:
        return f"{values[0]:g}"
    q = statistics.quantiles(values, n=4, method="inclusive")
    return f"{values[0]:g} / {q[0]:g} / {statistics.median(values):g} / {q[2]:g} / {values[-1]:g}"


def summarise(bot, runs):
    wins = [r for r in runs if r["won"]]
    losses = [r for r in runs if not r["won"] and r["ended"]]
    unfinished = [r for r in runs if not r["ended"]]
    reached = [r for r in runs if r["boss_power"] >= 0]
    print(f"bot {bot}: {len(runs)} runs, level {runs[0]['level']}")
    print(f"  win rate          {100.0 * len(wins) / len(runs):.0f}% ({len(wins)}/{len(runs)})")
    if unfinished:
        print(f"  unfinished        {len(unfinished)} (hit --max-seconds)")
    clear = [r["seconds"] for r in wins]
    print(f"  clear time (s)    {statistics.mean(clear):.1f} mean" if clear else "  clear time (s)    -")
    print(f"  reached the boss  {100.0 * len(reached) / len(runs):.0f}%")
    print("  at boss  power    " + quantiles([r["boss_power"] for r in reached]) + "  (min/q1/median/q3/max)")
    print("  at boss  soldiers " + quantiles([r["boss_soldiers"] for r in reached]))
    print("  peak soldiers     " + quantiles([r["peak_soldiers"] for r in runs]))
    print("  death time (s)    " + quantiles([r["seconds"] for r in losses]))
    for t in (5, 15, 30, 60):
        if f"soldiers_{t}" in runs[0]:
            alive = [r for r in runs if r["seconds"] >= t]
            army = quantiles([r[f"soldiers_{t}"] for r in alive])
            tier = quantiles([r[f"tier_{t}"] for r in alive])
            print(f"  at {t:>2} s  soldiers {army}  weapon tier {tier}")
    lost_at_boss = [r["boss_hp_left"] for r in losses if r["boss_hp_left"] >= 0]
    if lost_at_boss:
        print("  boss hp left when lost " + quantiles(lost_at_boss))


def main(path):
    runs = [json.loads(line) for line in open(path, encoding="utf-8") if line.strip()]
    if not runs:
        print("playtest: no runs")
        return 1
    for bot in dict.fromkeys(r["bot"] for r in runs):
        summarise(bot, [r for r in runs if r["bot"] == bot])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
