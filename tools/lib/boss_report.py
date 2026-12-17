#!/usr/bin/env python3
"""P4-A2 boss-fight report (GAME_BALANCE.md 15, TEST_PLAN.md section 4).

Reads the JSON lines of `tools/playtest.sh --raw` and prints, per bot, the figures P4-A2 is judged
by. Fields an older build does not write are shown as "-".

  boss_report.py RUNS.txt [RUNS.txt ...]           report of the runs (files are merged)
  boss_report.py --diff BASE.txt NEW.txt           per-seed check that everything up to the boss's
                                                   arrival is identical (exit 1 on a difference)
"""
import json
import statistics as st
import sys

KINDS = ("charge", "jump", "smash")
# What the run looked like when the boss arrived. All of it is decided before the boss fight.
PRE_BOSS = ("boss_power", "boss_soldiers", "army_boss", "boss_tier", "gate_rows", "barrel_rows",
            "gate_gaps", "growth_gates")


def load(paths):
    runs = []
    for path in paths:
        with open(path) as f:
            runs += [json.loads(line) for line in f if line.startswith("{")]
    return runs


def pct(n, d):
    return f"{100.0 * n / d:.0f}%" if d else "-"


def q(values, p):
    v = sorted(values)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p
    lo = int(k)
    hi = min(lo + 1, len(v) - 1)
    return v[lo] + (v[hi] - v[lo]) * (k - lo)


def fmt(x, digits=1):
    return "-" if x is None or x != x else f"{x:.{digits}f}"


def report(runs):
    for bot in sorted({r["bot"] for r in runs}):
        rows = [r for r in runs if r["bot"] == bot]
        print(f"\n### {bot}（{len(rows)} 局）\n")
        print("| 指標 | 值 |\n| --- | --- |")
        for name, value in figures(rows):
            print(f"| {name} | {value} |")


def figures(rows):
    n = len(rows)
    reached = [r for r in rows if r["boss_power"] >= 0]
    won = [r for r in rows if r["won"]]
    out = [("整局勝率", pct(len(won), n))]
    out.append(("Boss 到達率／Boss 戰勝率", f"{pct(len(reached), n)} / "
                f"{pct(sum(r['won'] for r in reached), len(reached))}"))
    clear = [r["seconds"] for r in won]
    out.append(("通關時間 中位／P90（秒）", f"{fmt(q(clear, .5))} / {fmt(q(clear, .9))}"))
    fight = [r["boss_seconds"] for r in reached]
    out.append(("Boss 戰 中位／P90／最長（秒）",
                f"{fmt(q(fight, .5))} / {fmt(q(fight, .9))} / {fmt(max(fight) if fight else None)}"))
    won_fight = [r["boss_seconds"] for r in reached if r["won"]]
    out.append(("Boss 戰（勝）中位／P90（秒）", f"{fmt(q(won_fight, .5))} / {fmt(q(won_fight, .9))}"))
    if not reached:
        return out
    m = len(reached)
    stats = [r.get("boss_attack_stats", {}) for r in reached]
    warned = {k: sum(s.get(k, {}).get("warned", 0) for s in stats) for k in KINDS}
    total = sum(warned.values())
    done = {k: sum(s.get(k, {}).get("resolved", 0) for s in stats) for k in KINDS}
    out.append(("每場攻擊（預警）／完成", f"{total / m:.2f} / {sum(done.values()) / m:.2f}"))
    out.append(("衝撞／跳躍／重拳 出現", " / ".join(f"{warned[k]}（{pct(warned[k], total)}）" for k in KINDS)))
    finished = sum(done.values())
    out.append(("完成的攻擊 衝撞／跳躍／重拳", " / ".join(f"{done[k]}（{pct(done[k], finished)}）" for k in KINDS)))
    for k in KINDS:
        out.append((f"{k} 完成／命中／完全閃避／取消", attack_line(k, stats)))
        out.append((f"{k} 每次帶走（實際／站著不動）", loss_line(k, stats)))
    out.append(("至少一次重拳（預警／完成）的場數", f"{pct(sum(s.get('smash', {}).get('warned', 0) > 0 for s in stats), m)} / "
                f"{pct(sum(s.get('smash', {}).get('resolved', 0) > 0 for s in stats), m)}"))
    out.append(("三種攻擊都完成的場數", pct(sum(all(s.get(k, {}).get("resolved", 0) > 0 for k in KINDS) for s in stats), m)))
    gaps = [g for r in reached for g in r.get("boss_smash_gaps", [])]
    if gaps:
        out.append(("重拳開始時距離 平均／中位（m）", f"{st.mean(gaps):.2f} / {q(gaps, .5):.2f}"))
    for k, name in enumerate(KINDS):
        sums = [r["boss_share_sum"][k] for r in reached if len(r.get("boss_share_sum", [])) > k]
        if sums and done[name]:
            out.append((f"{name} 每次帶走比例（÷ 預警時場上）", f"{100 * sum(sums) / done[name]:.1f}%"))
    phase_kinds(reached, out)
    ready = [r["boss_smash_ready"] for r in reached if "boss_smash_ready" in r]
    if ready:
        out.append(("選招時重拳符合條件", pct(sum(ready), total)))
    gaps = [r["boss_min_gap"] for r in reached if r["boss_min_gap"] >= 0]
    out.append(("最近距離 中位／最小（m）", f"{fmt(q(gaps, .5), 2)} / {fmt(min(gaps) if gaps else None, 2)}"))
    close = [r["boss_close_share"] for r in reached if "boss_close_share" in r]
    out.append(("近距離（≤ near_gap + 0.5 m）時間比例", f"{100 * st.mean(close):.0f}%" if close else "-"))
    phases = max(len(r["boss_phase_s"]) for r in reached)
    out.append(("進入各生命值階段", " / ".join(
        pct(sum(len(r["boss_phase_s"]) > p for r in reached), m) for p in range(phases))))
    full = [r for r in reached if r["won"] and r["boss_enrage_end"] < 1.0]
    out.append(("完全狂暴前結束（勝）", pct(len(full), m)))
    out.append(("時間壓力開始前結束（勝）",
                pct(sum(1 for r in reached if r["won"] and r["boss_enrage_end"] <= 0.0), m)))
    out.append(("Boss 登場 場上／預備／武器（中位）",
                f"{q([r['army_boss']['field'] for r in reached], .5):g} / "
                f"{q([r['army_boss']['reserve'] for r in reached], .5):g} / "
                f"{fmt(q([r['boss_tier'] for r in reached if 'boss_tier' in r], .5), 0)}"))
    with_res = [r for r in reached if r["army_boss"]["reserve"] > 0]
    without = [r for r in reached if r["army_boss"]["reserve"] == 0]
    out.append(("有預備隊：局數／Boss 戰勝率／中位時間", side(with_res)))
    out.append(("無預備隊：局數／Boss 戰勝率／中位時間", side(without)))
    for lo, hi in ((0, 100), (100, 300), (300, 600), (600, 10 ** 9)):
        g = [r for r in reached if lo <= r["boss_soldiers"] < hi]
        label = f"{lo}+" if hi > 10 ** 8 else f"{lo}～{hi - 1}"
        out.append((f"登場總兵力 {label}：局數／Boss 戰勝率／中位時間", side(g)))
    lost = [r["boss_lost"] for r in reached]
    out.append(("Boss 戰損失人數 平均／中位", f"{st.mean(lost):.1f} / {q(lost, .5):g}"))
    dodges = [r["boss_dodges"] for r in reached if "boss_dodges" in r]
    if dodges:
        out.append(("完美閃避／成功迴避（次）", f"{sum(d['perfect'] for d in dodges)} / "
                    f"{sum(d['partial'] for d in dodges)}（每場 {sum(d['perfect'] + d['partial'] for d in dodges) / m:.2f}）"))
    return out


def side(rows):
    if not rows:
        return "0 / - / -"
    return (f"{len(rows)} / {pct(sum(r['won'] for r in rows), len(rows))} / "
            f"{fmt(q([r['boss_seconds'] for r in rows], .5))}")


def attack_line(k, stats):
    s = [x[k] for x in stats if k in x]
    done = sum(x["resolved"] for x in s)
    hit = sum(x["hit"] for x in s)
    return (f"{done} / {pct(hit, done)} / {pct(done - hit, done)} / "
            f"{sum(x['cancelled'] for x in s)}") if s else "-"


def loss_line(k, stats):
    s = [x[k] for x in stats if k in x]
    done = sum(x["resolved"] for x in s)
    known = sum(x["still_known"] for x in s)
    still = sum(x["still_knocked"] for x in s if x["still_known"] > 0)
    if not done:
        return "-"
    return f"{sum(x['knocked'] for x in s) / done:.1f} / {still / known:.1f}" if known else "-"


def phase_kinds(reached, out):
    counts = {}
    for r in reached:
        for slot, n in enumerate(r.get("boss_phase_kinds", [])):
            counts[slot] = counts.get(slot, 0) + n
    if not counts:
        return
    for phase in range(max(counts) // 3 + 1):
        c = [counts.get(phase * 3 + k, 0) for k in range(3)]
        out.append((f"第 {phase + 1} 階段 衝撞／跳躍／重拳", " / ".join(pct(x, sum(c)) for x in c)
                    + f"（{sum(c)} 次）"))


def pre_boss(r, at):
    """Everything about a run up to the boss's arrival (`at` seconds; -1 if unknown)."""
    out = {k: r.get(k) for k in PRE_BOSS if k in r}
    out["reached"] = r["boss_power"] >= 0
    out["army_first_pre"] = {k: v for k, v in r.get("army_first", {}).items()
                             if out["reached"] and v is not None and (at < 0 or v <= at)}
    if not out["reached"]:
        # A run that never reached the boss is identical as a whole.
        out["seconds"] = r["seconds"]
        out["won"] = r["won"]
    return out


def diff(base_path, new_path):
    new_raw = {(r["bot"], r["seed"]): r for r in load([new_path])}
    at = {k: r.get("boss_at", -1) for k, r in new_raw.items()}
    base = {(r["bot"], r["seed"]): pre_boss(r, at.get((r["bot"], r["seed"]), -1))
            for r in load([base_path])}
    new = {k: pre_boss(r, at[k]) for k, r in new_raw.items()}
    bad = 0
    for key in sorted(base.keys() & new.keys()):
        keys = base[key].keys() & new[key].keys()
        changed = [k for k in sorted(keys) if base[key][k] != new[key][k]]
        if changed:
            bad += 1
            print(f"{key}: {', '.join(changed)}")
    print(f"pre-boss differences: {bad} of {len(base.keys() & new.keys())} runs "
          f"({len(base.keys() ^ new.keys())} unmatched)")
    return 1 if bad else 0


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--diff":
        sys.exit(diff(sys.argv[2], sys.argv[3]))
    report(load(sys.argv[1:]))
