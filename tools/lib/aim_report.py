#!/usr/bin/env python3
"""P4-A3 boss-aim comparison (GAME_BALANCE.md 16, TEST_PLAN.md section 4).

Reads `tools/playtest.sh --raw` outputs of several configurations and prints, per bot, one column
per configuration with the figures P4-A3 is judged by, plus the change against the first column.

  aim_report.py LABEL=RUNS.txt [LABEL=RUNS.txt ...]
"""
import json
import statistics as st
import sys

STATES = ("進場", "休息／追擊", "預警", "衝撞", "跳躍", "收招")
KINDS = ("charge", "jump", "smash")


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f if line.startswith("{")]


def q(values, p):
    v = sorted(values)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p
    lo = int(k)
    hi = min(lo + 1, len(v) - 1)
    return v[lo] + (v[hi] - v[lo]) * (k - lo)


def pct(n, d):
    return 100.0 * n / d if d else float("nan")


def figures(rows):
    """Name -> number for one bot and one configuration."""
    reached = [r for r in rows if r["boss_power"] >= 0]
    fight = [r["boss_seconds"] for r in reached]
    out = {
        "局數": len(rows),
        "進入 Boss 戰": len(reached),
        "整局勝率 %": pct(sum(r["won"] for r in rows), len(rows)),
        "Boss 戰勝率 %": pct(sum(r["won"] for r in reached), len(reached)),
        "Boss 戰 中位（秒）": q(fight, .5),
        "Boss 戰 P90（秒）": q(fight, .9),
        "Boss 戰 最長（秒）": max(fight) if fight else float("nan"),
        "攻擊次數 中位": q([r["boss_attacks"] for r in reached], .5),
        "攻擊次數 平均": float(st.mean([r["boss_attacks"] for r in reached])) if reached else float("nan"),
    }
    for k, name in zip(KINDS, ("衝撞", "跳躍", "重拳")):
        warned = sum(r.get("boss_attack_stats", {}).get(k, {}).get("warned", 0) for r in reached)
        out[f"{name} 每場"] = warned / len(reached) if reached else float("nan")
    aimed = [r for r in reached if "aim_launched" in r]
    launched = sum(r["aim_launched"] for r in aimed)
    landed_state = [sum(r["aim_by_state"]["landed"][s] for r in aimed) for s in range(len(STATES))]
    launched_state = [sum(r["aim_by_state"]["launched"][s] for r in aimed) for s in range(len(STATES))]
    landed = sum(landed_state)
    out["實際命中率 %"] = pct(landed, launched)
    out["幾何可命中 %"] = pct(sum(r["aim_on_target"] for r in aimed), launched)
    out["有效傷害比例 %"] = pct(landed, sum(r["aim_power_s"] for r in aimed))
    for s, name in enumerate(STATES):
        out[f"傷害占比 {name} %"] = pct(landed_state[s], landed)
    out["預警期間 命中率 %"] = pct(landed_state[2], launched_state[2])
    side_landed = [sum(r["aim_by_side"]["landed"][k] for r in aimed) for k in (0, 1)]
    side_launched = [sum(r["aim_by_side"]["launched"][k] for r in aimed) for k in (0, 1)]
    side_seconds = [sum(r["aim_by_side"]["seconds"][k] for r in aimed) for k in (0, 1)]
    out["偏離中心 時間占比 %"] = pct(side_seconds[1], sum(side_seconds))
    out["正對 命中率 %"] = pct(side_landed[0], side_launched[0])
    out["偏離 命中率 %"] = pct(side_landed[1], side_launched[1])
    out["偏離 傷害占比 %"] = pct(side_landed[1], landed)
    wins = [r for r in reached if r["won"]]
    out["結算剩餘兵力 中位（勝）"] = q([r["end_soldiers"] for r in wins], .5) if wins else float("nan")
    out["Boss 戰損失 中位"] = q([r["boss_lost"] for r in reached], .5)
    for p in (1, 2):
        out[f"進入第 {p + 1} 階段 %"] = pct(sum(len(r["boss_phase_s"]) > p for r in reached), len(reached))
    out["時間壓力前結束（勝）%"] = pct(sum(r["won"] and r["boss_enrage_end"] <= 0.0 for r in reached),
                                    len(reached))
    out["完全狂暴前結束（勝）%"] = pct(sum(r["won"] and r["boss_enrage_end"] < 1.0 for r in reached),
                                    len(reached))
    return out


def fmt(v):
    if isinstance(v, int):
        return str(v)
    return "-" if v != v else f"{v:.1f}"


def delta(v, base):
    if isinstance(v, int) or v != v or base != base:
        return ""
    d = v - base
    return f"（{'+' if d >= 0 else ''}{d:.1f}）" if abs(d) >= 0.05 else ""


def main(args):
    configs = []
    for arg in args:
        label, path = arg.split("=", 1)
        configs.append((label, load(path)))
    bots = sorted({r["bot"] for _, runs in configs for r in runs})
    for bot in bots:
        cols = [(label, figures([r for r in runs if r["bot"] == bot])) for label, runs in configs]
        print(f"\n### {bot}\n")
        print("| 指標 | " + " | ".join(label for label, _ in cols) + " |")
        print("| --- |" + " --- |" * len(cols))
        base = cols[0][1]
        for name in base:
            cells = [fmt(f[name]) + (delta(f[name], base[name]) if i else "")
                     for i, (_, f) in enumerate(cols)]
            print(f"| {name} | " + " | ".join(cells) + " |")


if __name__ == "__main__":
    main(sys.argv[1:])
