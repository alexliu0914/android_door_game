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
    print(f"  clear time (s)    {statistics.mean(clear):.1f} mean, {statistics.median(clear):.1f} median"
          if clear else "  clear time (s)    -")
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
        boss_details(reached)


def attack_line(kind, stats):
    """Hit and dodge rates and soldiers taken over attacks that landed; the boss's death cancels
    some warned attacks, and those are neither hits nor dodges, so they are reported apart."""
    warned = sum(x["warned"] for x in stats)
    if not warned:
        return f"{kind:<6} hit/dodged -"
    # Older runs have no "resolved": there every warned attack counted.
    landed = sum(x.get("resolved", x["warned"]) for x in stats)
    cancelled = sum(x.get("cancelled", 0) for x in stats)
    hit = sum(x["hit"] for x in stats)
    knocked = sum(x["knocked"] for x in stats)
    known = sum(x["still_known"] for x in stats)
    still = sum(x["still_knocked"] for x in stats if x["still_known"] > 0)
    line = (f"{kind:<6} hit/dodged {pct(hit, landed)} / {pct(landed - hit, landed)} of {landed} landed"
            f" ({warned} warned, {cancelled} cancelled by the boss's death)")
    if landed:
        line += f"; {knocked / landed:.2f} soldiers an attack"
    if known:
        line += f", {still / known:.2f} had the squad stood still (same attacks)"
    return line


def boss_details(reached):
    """P4-A figures: the boss fight attack by attack (TEST_PLAN.md section 4)."""
    if not reached or "boss_attack_stats" not in reached[0]:
        return
    n = len(reached)
    lives = sorted(r["boss_seconds"] for r in reached)
    print(f"  boss fight (s)    mean {statistics.mean(lives):.1f}, median {statistics.median(lives):.1f},"
          f" {percentiles(lives, (90,))}, longest {lives[-1]:g}")
    total = {k: sum(r["boss_attack_stats"][k]["warned"] for r in reached) for k in ("charge", "jump")}
    attacks = sum(total.values())
    print(f"  boss attacks      {attacks / n:.2f} a fight; charge {pct(total['charge'], attacks)},"
          f" jump {pct(total['jump'], attacks)}")
    both = sum(1 for r in reached if all(r["boss_attack_stats"][k]["warned"] > 0 for k in ("charge", "jump")))
    print(f"  saw both attacks  {pct(both, n)} of fights")
    first = {}
    for r in reached:
        if r["boss_order"]:
            first[r["boss_order"][0]] = first.get(r["boss_order"][0], 0) + 1
    print("  first attack      " + ", ".join(f"{k} {pct(v, n)}" for k, v in sorted(first.items())))
    lost = [r["boss_lost"] for r in reached]
    print(f"  soldiers lost     mean {statistics.mean(lost):.1f}, median {statistics.median(lost):g}"
          " (start of the fight to its end, all causes)")
    for k in ("charge", "jump"):
        print("  " + attack_line(k, [r["boss_attack_stats"][k] for r in reached]))
    gaps = [r["boss_min_gap"] for r in reached if r["boss_min_gap"] >= 0]
    print("  closest gap (m)   " + quantiles(gaps) + "  (army front to boss front, between attacks)")
    strafed = sum(1 for r in reached if r["boss_strafe_m"] >= 1.0)
    print(f"  strafed >= 1 m    {pct(strafed, n)} of fights; mean {statistics.mean([r['boss_strafe_m'] for r in reached]):.1f} m,"
          f" {statistics.mean([r['boss_strafe_s'] for r in reached]):.1f} s a fight")
    for p in range(max(len(r["boss_phase_s"]) for r in reached)):
        t = [r["boss_phase_s"][p] for r in reached if len(r["boss_phase_s"]) > p]
        print(f"  phase {p + 1} time (s)  mean {statistics.mean(t):.1f} over the {len(t)} fights reaching it")
    calm = [min(t, 8.0) for t in lives]
    ramp = [min(max(t - 8.0, 0.0), 6.0) for t in lives]
    full = [max(t - 14.0, 0.0) for t in lives]
    print(f"  time by enrage    0-8 s {statistics.mean(calm):.1f}, 8-14 s {statistics.mean(ramp):.1f},"
          f" after 14 s {statistics.mean(full):.1f} (mean a fight)")
    early = sum(1 for r in reached if r["won"] and r["boss_enrage_end"] < 1.0)
    print(f"  won before full enrage {pct(early, n)}")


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
