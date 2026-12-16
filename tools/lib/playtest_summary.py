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
    if "gate_rows" in runs[0]:
        details(runs, wins, reached)


def pct(part, whole):
    return f"{100.0 * part / whole:.0f}%" if whole else "-"


def percentiles(values, ps=(50, 90, 95)):
    if not values:
        return "-"
    values = sorted(values)
    out = []
    for p in ps:
        k = min(len(values) - 1, max(0, round(p / 100.0 * (len(values) - 1))))
        out.append(f"P{p} {values[k]:g}")
    return " / ".join(out)


def details(runs, wins, reached):
    """D24 figures: schedule shape, gates, rewards and the boss fight."""
    n = len(runs)
    gate_gaps = [g for r in runs for g in r["gate_gaps"]]
    event_gaps = [g for r in runs for g in r["event_gaps"][1:]]
    longest = [max(r["event_gaps"][1:]) for r in runs if len(r["event_gaps"]) > 1]
    print("  schedule rows     gates " + quantiles([r["gate_rows"] for r in runs])
          + " | barrels " + quantiles([r["barrel_rows"] for r in runs])
          + " | spikes " + quantiles([r["spike_traps"] for r in runs]))
    print("  gate-gate gap (s) " + quantiles(gate_gaps)
          + f"  (in 1.4-2.6 s: {pct(sum(1.4 <= g <= 2.6 for g in gate_gaps), len(gate_gaps))})")
    if event_gaps:
        print(f"  event gap (s)     mean {statistics.mean(event_gaps):.2f}; longest per run "
              + quantiles(longest) + "  (after the opening barrel row)")
    layouts = {r["layout"] for r in runs}
    print(f"  layouts           {len(layouts)} different first-16 orders in {n} seeds")
    print("  peak soldiers     " + percentiles([r["peak_soldiers"] for r in runs]))
    print(f"  over 60 s / 90 s  {pct(sum(r['seconds'] > 60 for r in runs), n)}"
          f" / {pct(sum(r['seconds'] > 90 for r in runs), n)}")
    neg = sum(r["negative_growth_passed"] for r in runs)
    grown = sum(r["growth_passed"] for r in runs)
    passed = sum(r["gates_passed"] for r in runs)
    print(f"  gates passed      {passed / n:.1f} a run; growth gates {pct(grown, passed)} of them,"
          f" filled to the top {pct(sum(r['growth_filled'] for r in runs), grown)};"
          f" negative growth gates turned positive {pct(sum(r['negative_flipped'] for r in runs), neg)}"
          f" ({neg} passed)")
    effects = {}
    for r in runs:
        for k, v in r["passed_by_effect"].items():
            effects[k] = effects.get(k, 0) + v
    print("  gates by effect   " + ", ".join(f"{k} {pct(v, passed)}" for k, v in sorted(effects.items(), key=lambda x: -x[1])))
    print(f"  rewards           {statistics.mean([r['rewards'] for r in runs]):.1f} barrel rewards a run;"
          f" sealed gates passed unbroken {sum(r['sealed_missed'] for r in runs)}")
    if reached:
        lives = [r["boss_seconds"] for r in reached]
        before = [r for r in reached if r["won"] and r["boss_attacks"] == 0]
        print("  boss fight (s)    " + quantiles(lives) + f"; won {pct(sum(r['won'] for r in reached), len(reached))} of those reaching it")
        print(f"  boss attacks      mean {statistics.mean([r['boss_attacks'] for r in reached]):.1f};"
              f" killed before its first warning {pct(len(before), len(reached))}")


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
