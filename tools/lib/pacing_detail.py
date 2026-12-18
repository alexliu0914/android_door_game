"""P4-A4 formal-validation sections of pacing_report.py (GAME_BALANCE.md 17): when the field first
fills, how far the early army moved seed for seed, the boss's arrival power and the gold frame by
both rules. Every percentage names its numerator and denominator."""
from pacing_report import A, BOTS, TIMES, alive, boss_total, f0, f1, of, pct, q, table, total_at

FULL_BY = ("20", "25", "30", "35", "40")


def first_full(base, new, bot):
    """First time the field held 300 (the army first reached 300; the field fills first)."""
    rows = []
    for label, runs in ((A[0], base), (A[1], new)):
        rs = of(runs, bot)
        t = [r["army_first"]["300"] for r in rs if "300" in r.get("army_first", {})]
        cells = [label, " / ".join(f1(q(t, p)) for p in (10, 25, 50, 75, 90)), pct(len(rs) - len(t), len(rs))]
        for by in FULL_BY:
            n = sum(1 for x in t if x <= float(by))
            # Among the survivors only runs still alive at `by` count, or a run that filled and then
            # fell would lift the share (PR #9 review).
            living = [r for r in rs if alive(r, by)]
            n_alive = sum(1 for r in living if r.get("army_first", {}).get("300", 1e9) <= float(by))
            cells.append(f"{pct(n, len(rs))}；存活 {pct(n_alive, len(living))}")
        rows.append(cells)
    head = ["版本", "P10 / P25 / P50 / P75 / P90（秒，滿編的局）", "從未滿編"] + [f"≤ {b} 秒：全部；存活" for b in FULL_BY]
    return table(head, rows)


def full_delay(base, new, bot):
    """Seed for seed: how much later the new version first fills the field."""
    d, lost, gained = [], 0, 0
    for (b, s), r in base.items():
        if b != bot or (b, s) not in new:
            continue
        x, y = r.get("army_first", {}).get("300"), new[(b, s)].get("army_first", {}).get("300")
        if x is not None and y is not None:
            d.append(y - x)
        lost += x is not None and y is None
        gained += x is None and y is not None
    return (f"兩版都滿編 {len(d)} 局，延後 P50 {f1(q(d, 50))} 秒、P90 {f1(q(d, 90))} 秒；"
            f"{A[0]}滿編但{A[1]}未滿編 {lost} 局，反之 {gained} 局")


def early_diff(base, new, bot):
    """Total army seed for seed: how many seeds alive in both differ, and by how much."""
    rows = []
    for t in TIMES:
        both = diff = 0
        dead_mismatch = 0
        deltas = []
        for (b, s), r in base.items():
            if b != bot or (b, s) not in new:
                continue
            x, y = total_at(r, t), total_at(new[(b, s)], t)
            if x is None or y is None:
                dead_mismatch += (x is None) != (y is None)
                continue
            both += 1
            if x != y:
                diff += 1
                deltas.append(y - x)
        spread = f"{f0(q(deltas, 50))} / {f0(min(deltas))} / {f0(max(deltas))}" if deltas else "-"
        rows.append([t + " 秒", str(both), pct(diff, both), spread, str(dead_mismatch)])
    head = ["時間", "兩版都存活（局）", f"兵力不同（{A[1]} − {A[0]}）", "差 P50 / 最小 / 最大（不同的局）", "只有一版陣亡（局）"]
    return table(head, rows)


def boss_power(base, new, bot):
    rows = []
    for label, runs in ((A[0], base), (A[1], new)):
        rs = [r for r in of(runs, bot) if boss_total(r) is not None]
        power = [r["boss_power"] for r in rs]
        lasting = [r["boss_lasting_power"] for r in rs if r.get("boss_lasting_power", -1) >= 0]
        reserve = [r["army_boss"]["reserve"] for r in rs]
        rows.append([label, str(len(rs)), " / ".join(f0(q(power, p)) for p in (10, 50, 90)),
                     " / ".join(f0(q(lasting, p)) for p in (10, 50, 90)) if lasting else "-",
                     " / ".join(f0(q(reserve, p)) for p in (50, 90, 95))])
    head = ["版本", "登場局數", "HUD 戰力 P10 / P50 / P90", "持久火力 P10 / P50 / P90（不含木桶加成）", "預備隊 P50 / P90 / P95"]
    return table(head, rows)


def gold(runs, bot, rows_with=None):
    """Growth gates that arrived, at the step before their row was passed: the spawn-time rule
    (gain > compare_gain) against the live rule (D30); frames over the whole time each was seen."""
    gates = [g for r in of(runs, bot) for g in r.get("growth_gates", [])
             if not g.get("cleared") and not g.get("unfinished") and g.get("gold_frames")]
    if rows_with is not None:
        gates = [g for g in gates if rows_with in g.get("row", "").split("+")]
    spawn = [g for g in gates if g["gold_spawn"]]
    live = [g for g in gates if g["gold_live"]]
    wrong = [g for g in spawn if not g["gold_live"]]
    missed = [g for g in live if not g["gold_spawn"]]
    frames = sum(g["gold_frames"][0] for g in gates)
    differ = sum(g["gold_frames"][3] for g in gates)
    return [
        str(len(gates)),
        pct(len(spawn), len(gates)),
        pct(len(live), len(gates)),
        pct(len(wrong), len(spawn)),
        pct(sum(1 for g in wrong if g["chosen"]), len(wrong)),
        pct(len(missed), len(live)),
        pct(differ, frames),
    ]


def gold_table(runs):
    head = ["bot／門排", "成長門（樣本）", "生成時規則亮", "即時規則亮", "生成時規則誤亮（亮的門中）", "誤亮且被選",
            "即時亮但生成時規則沒亮", "兩規則不同的幀（成長門出現的幀）"]
    rows = []
    for bot in BOTS:
        rows.append([f"{bot} 全部"] + gold(runs, bot))
        rows.append([f"{bot} 旁邊是倍率門"] + gold(runs, bot, "multiply"))
    return table(head, rows)


def sections(base, new, bot):
    return [f"\n#### {bot}：首次滿編", first_full(base, new, bot), "\n" + full_delay(base, new, bot),
            f"\n#### {bot}：逐 seed 總兵力差異", early_diff(base, new, bot),
            f"\n#### {bot}：Boss 登場戰力與預備隊", boss_power(base, new, bot)]
