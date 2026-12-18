#!/usr/bin/env python3
"""P4-A4 head-count pacing report (GAME_BALANCE.md 17, TEST_PLAN.md section 4). Read-only.

Reads two `tools/playtest.sh --raw` outputs of the same seeds (the baseline and the change), with
the bots greedy, mediocre and their -nododge controls, and prints markdown: the army over time,
milestones, full-field rate, soldier sources, weapon tier, growth gates, the boss fight, the
no-dodge control, weak runs grouped by the baseline's seeds, and the large-army boss figures.

  pacing_report.py BASE.txt NEW.txt [--seeds FIRST-LAST] [--labels 基準名,新版名]
"""
import json
import statistics as st
import sys

TIMES = ["5", "10", "15", "20", "25", "30", "35", "40"]
MILESTONES = ["100", "200", "300", "500", "1000"]
FIELD = 300
BOTS = ("greedy", "mediocre")
## The two versions' names in headings (--labels).
A = ["基準", "新版"]


def load(path, lo, hi):
    runs = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("{"):
                r = json.loads(line)
                if lo <= r["seed"] <= hi:
                    runs[(r["bot"], r["seed"])] = r
    return runs


def q(values, p):
    v = sorted(values)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p / 100.0
    i = int(k)
    j = min(i + 1, len(v) - 1)
    return v[i] + (v[j] - v[i]) * (k - i)


def f0(x):
    return "-" if x != x else f"{x:.0f}"


def f1(x):
    return "-" if x != x else f"{x:.1f}"


def pct(n, d):
    """A share with its numerator and denominator, so every percentage names its sample."""
    return f"{100.0 * n / d:.1f}%（{n}/{d}）" if d else "-"


def total_at(r, t):
    a = r.get("army_at", {}).get(t)
    return None if a is None else a[0] + a[1]


def boss_total(r):
    b = r.get("army_boss") or {}
    return b["field"] + b["reserve"] if b else None


def table(head, rows):
    out = ["| " + " | ".join(head) + " |", "|" + " --- |" * len(head)]
    out += ["| " + " | ".join(str(c) for c in row) + " |" for row in rows]
    return "\n".join(out)


def of(runs, bot):
    return [r for (b, _), r in sorted(runs.items()) if b == bot]


def army_curve(base, new, bot):
    rows = []
    for t in TIMES + ["boss"]:
        cells = [t + (" 秒" if t != "boss" else " 登場")]
        for runs in (base, new):
            v = [boss_total(r) if t == "boss" else total_at(r, t) for r in of(runs, bot)]
            v = [x for x in v if x is not None]
            cells.append(" / ".join(f0(q(v, p)) for p in (10, 50, 90, 95)) + f"（{len(v)}）")
        rows.append(cells)
    return table(["時間", f"{A[0]} P10 / P50 / P90 / P95（樣本）", f"{A[1]} P10 / P50 / P90 / P95（樣本）"], rows)


def field_reserve(base, new, bot):
    rows = []
    for t in TIMES:
        cells = [t + " 秒"]
        for runs in (base, new):
            a = [r["army_at"][t] for r in of(runs, bot) if t in r.get("army_at", {})]
            field = [x[0] for x in a]
            reserve = [x[1] for x in a]
            full = sum(1 for x in field if x >= FIELD)
            cells.append(f"{f0(q(field, 50))} / {f0(q(reserve, 50))} / {f0(q(reserve, 90))} / {pct(full, len(a))}")
        rows.append(cells)
    head = ["時間", f"{A[0]} 場上 P50 / 預備 P50 / 預備 P90 / 滿編率", f"{A[1]} 同左"]
    return table(head, rows)


def milestones(base, new, bot):
    rows = []
    for m in MILESTONES:
        cells = [m + " 人"]
        for runs in (base, new):
            rs = of(runs, bot)
            t = [r["army_first"][m] for r in rs if m in r.get("army_first", {})]
            cells.append(f"{pct(len(t), len(rs))}，P50 {f1(q(t, 50))} 秒，P10 {f1(q(t, 10))} 秒")
        rows.append(cells)
    return table(["首次達到", f"{A[0]}：達到率，時間", f"{A[1]}：達到率，時間"], rows)


def sources(base, new, bot):
    names = set()
    sums = []
    for runs in (base, new):
        s = {}
        for r in of(runs, bot):
            for k, v in r.get("sources", {}).items():
                s[k] = s.get(k, 0.0) + v
        names |= set(s)
        sums.append(s)
    rows = []
    for k in sorted(names, key=lambda k: -sums[0].get(k, 0.0)):
        cells = [k]
        for s in sums:
            pos = sum(v for n, v in s.items() if v > 0 and n != "lost")
            v = s.get(k, 0.0)
            share = pct(v, pos) if k != "lost" else "-"
            cells.append(f"{v / max(1, len(of(base, bot))):.1f} / {share}")
        rows.append(cells)
    return table(["來源", f"{A[0]} 每局平均 / 占增員", f"{A[1]} 同左"], rows)


def tier_groups(base, new, bot):
    """By weapon tier at 15 s among the runs alive then; runs that fell before 15 s are their own row."""
    rows = []
    groups = [(f"15 秒武器 {t} 階（存活）", lambda r, t=t: alive(r, "15") and r.get("tier_15") == t)
              for t in sorted({r.get("tier_15", 0) for r in base.values() if r["bot"] == bot})]
    groups.append(("15 秒前陣亡", lambda r: not alive(r, "15")))
    for name, test in groups:
        cells = [name + "（依各自版本分組）"]
        for runs in (base, new):
            rs = [r for r in of(runs, bot) if test(r)]
            at = [boss_total(r) for r in rs if boss_total(r) is not None]
            t30 = [total_at(r, "30") for r in rs if total_at(r, "30") is not None]
            won = sum(1 for r in rs if r["won"])
            cells.append(f"{len(rs)} 局，30 秒 P50 {f0(q(t30, 50))}，登場 P50 {f0(q(at, 50))}（{len(at)} 局），勝 {pct(won, len(rs))}")
        rows.append(cells)
    return table(["分組", f"{A[0]}", f"{A[1]}"], rows)


def alive(r, t):
    return t in r.get("army_at", {})


def tier_gap(runs, bot):
    groups = {}
    for r in of(runs, bot):
        if boss_total(r) is not None:
            groups.setdefault(r.get("tier_15", 0), []).append(boss_total(r))
    meds = {k: q(v, 50) for k, v in groups.items() if len(v) >= 10}
    if len(meds) < 2:
        return "-"
    return f"{max(meds.values()) / max(1.0, min(meds.values())):.2f} 倍（{max(meds.values()) - min(meds.values()):.0f} 人）"


def growth(runs, bot):
    arrived = chosen = negative = flipped = filled = beat = top_over = 0
    beat_share = []
    for r in of(runs, bot):
        for g in r.get("growth_gates", []):
            if g.get("cleared") or g.get("unfinished"):
                continue
            arrived += 1
            top, safe = g.get("top_gain"), g.get("safe")
            if top is not None and safe is not None and top > safe:
                top_over += 1
            if "beat_share" in g:
                beat += 1
                beat_share.append(g["beat_share"])
            if not g.get("chosen"):
                continue
            chosen += 1
            if g["start"] < 0:
                negative += 1
                flipped += 1 if g.get("value", 0) > 0 else 0
            filled += 1 if g.get("value", -1e9) >= g["top"] - 1e-3 else 0
    return [
        str(arrived),
        pct(top_over, arrived),
        pct(chosen, arrived),
        pct(flipped, negative),
        pct(filled, chosen),
        pct(beat, arrived),
        f"{q(beat_share, 50):.2f}" if beat_share else "-",
    ]


def growth_table(base, new):
    head = ["版本／bot", "成長門（樣本）", "最高收益 > 安全門", "選擇率", "轉正率（負起始被選）",
            "填滿率（被選）", "射擊中超過安全門", "超過時點（窗口比例 P50）"]
    rows = []
    for label, runs in ((A[0], base), (A[1], new)):
        for bot in BOTS:
            rows.append([f"{label} {bot}"] + growth(runs, bot))
    return table(head, rows)


def boss_row(runs, bot):
    rs = of(runs, bot)
    reached = [r for r in rs if r.get("boss_seconds", -1) >= 0]
    won = [r for r in reached if r["won"]]
    secs = [r["boss_seconds"] for r in reached]
    attacks = [r["boss_attacks"] for r in reached if r.get("boss_attacks", -1) >= 0]
    return [
        f"{len(rs)}",
        pct(sum(1 for r in rs if r["won"]), len(rs)),
        f"{len(reached)}",
        pct(len(won), len(reached)),
        f"{f1(q(secs, 50))} / {f1(q(secs, 90))}",
        f1(q(attacks, 50)),
    ]


def boss_table(base, new):
    head = ["版本／bot", "局數", "整局勝率", "進入 Boss 戰", "Boss 戰勝率", "Boss 戰 P50 / P90（秒）", "攻擊次數 P50"]
    rows = []
    for label, runs in ((A[0], base), (A[1], new)):
        for bot in BOTS + tuple(b + "-nododge" for b in BOTS):
            rows.append([f"{label} {bot}"] + boss_row(runs, bot))
    return table(head, rows)


def big_share(base, new, bot):
    rows = []
    for n in (300, 500, 800, 1000):
        cells = [f"Boss 登場 ≥ {n} 人"]
        for runs in (base, new):
            rs = [boss_total(r) for r in of(runs, bot) if boss_total(r) is not None]
            peak = [r["peak_soldiers"] for r in of(runs, bot)]
            cells.append(f"{pct(sum(1 for x in rs if x >= n), len(rs))}（最高兵力 ≥ {n}：{pct(sum(1 for x in peak if x >= n), len(peak))}）")
        rows.append(cells)
    return table(["門檻", f"{A[0]}", f"{A[1]}"], rows)


def weak_groups(base, new, bot):
    """Weak runs as the baseline played them, compared seed for seed; and each version's own.
    Runs that fell or never met the boss are kept apart from the ones that only came in weak."""
    groups = {
        "15 秒前陣亡": lambda r: not alive(r, "15"),
        "15 秒存活且武器 0 階": lambda r: alive(r, "15") and r.get("tier_15", 0) == 0,
        "20 秒前陣亡": lambda r: not alive(r, "20"),
        "20 秒存活且 < 30 人": lambda r: alive(r, "20") and total_at(r, "20") < 30,
        "未進 Boss 戰": lambda r: boss_total(r) is None,
        "Boss 登場 < 200 人（有登場）": lambda r: boss_total(r) is not None and boss_total(r) < 200,
    }
    rows = []
    for name, test in groups.items():
        seeds = [s for (b, s), r in base.items() if b == bot and test(r)]
        bw = sum(1 for s in seeds if base[(bot, s)]["won"])
        nw = sum(1 for s in seeds if (bot, s) in new and new[(bot, s)]["won"])
        own = [r for r in of(new, bot) if test(r)]
        ow = sum(1 for r in own if r["won"])
        rows.append([name, str(len(seeds)), pct(bw, len(seeds)), pct(nw, len(seeds)),
                     f"{len(own)} 局，{pct(ow, len(own))}"])
    head = [f"分組（依{A[0]}的 seed 固定）", "局數", f"{A[0]}勝率", f"{A[1]} 勝率（同 seed）", f"{A[1]} 自身分組：局數，勝率"]
    return table(head, rows)


def early(base, new, bot):
    rows = []
    for t in ("5", "10", "15", "20"):
        cells = [t + " 秒"]
        for runs in (base, new):
            rs = of(runs, bot)
            alive = [r for r in rs if t in r.get("army_at", {})]
            cells.append(f"存活 {pct(len(alive), len(rs))}，P50 {f0(q([total_at(r, t) for r in alive], 50))}")
        rows.append(cells)
    return table(["時間", f"{A[0]}", f"{A[1]}"], rows)


def strong_boss(runs, label):
    """Armies of 300 or more at the boss's arrival: dodging against the no-dodge control."""
    rows = []
    for bot in BOTS:
        for name in (bot, bot + "-nododge"):
            rs = [r for r in of(runs, name) if (boss_total(r) or 0) >= 300 and r.get("boss_seconds", -1) >= 0]
            won = sum(1 for r in rs if r["won"])
            secs = [r["boss_seconds"] for r in rs]
            left = [r["end_soldiers"] for r in rs if r["won"]]
            hits = [h for r in rs for h in r.get("boss_hit_log", []) if h[1] > 0]
            drop = [1.0 - h[4] / h[2] for h in hits if h[2] > 0]
            used = [h[3] - h[5] for h in hits]
            reserve0 = [r["army_boss"]["reserve"] for r in rs]
            reserve1 = [r["boss_end_army"][1] for r in rs if "boss_end_army" in r]
            rows.append([
                f"{label} {name}", str(len(rs)), pct(won, len(rs)), f"{f1(q(secs, 50))} / {f1(q(secs, 90))}",
                f0(q(left, 50)), f"{len(hits)}，{f1(100 * q(drop, 50))}% / {f1(100 * q(drop, 90))}%",
                f"{f0(q(used, 50))}", f"{f0(q(reserve0, 50))} → {f0(q(reserve1, 50))}",
            ])
    return rows


def strong_table(base, new):
    head = ["版本／bot（登場 ≥ 300 人）", "局數", "Boss 戰勝率", "Boss 戰 P50 / P90（秒）", "勝局剩餘兵力 P50",
            "命中次數，命中後戰力下降 P50 / P90", "每次命中消耗預備 P50", "預備隊 登場 → 結束 P50"]
    return table(head, strong_boss(base, A[0]) + strong_boss(new, A[1]))


def main(argv):
    lo, hi = 0, 10 ** 9
    if "--seeds" in argv:
        i = argv.index("--seeds")
        lo, hi = (int(x) for x in argv[i + 1].split("-"))
        argv = argv[:i] + argv[i + 2:]
    if "--labels" in argv:
        i = argv.index("--labels")
        A[:] = argv[i + 1].split(",")
        argv = argv[:i] + argv[i + 2:]
    base, new = load(argv[0], lo, hi), load(argv[1], lo, hi)
    # pacing_detail imports this module by name; run as a script, it must find this copy.
    sys.modules.setdefault("pacing_report", sys.modules[__name__])
    import pacing_detail

    out = [f"seed {lo}～{hi}" if hi < 10 ** 9 else "全部 seed"]
    for bot in BOTS:
        out += pacing_detail.sections(base, new, bot)
        out += [f"\n#### {bot}：總兵力（場上＋預備隊）", army_curve(base, new, bot),
                f"\n#### {bot}：場上、預備隊與滿編率", field_reserve(base, new, bot),
                f"\n#### {bot}：首次達到", milestones(base, new, bot),
                f"\n#### {bot}：前 20 秒", early(base, new, bot),
                f"\n#### {bot}：增員來源（lost 是損失，不計入占比）", sources(base, new, bot),
                f"\n#### {bot}：武器等級", tier_groups(base, new, bot),
                f"\n15 秒武器等級造成的 Boss 登場兵力差距（中位數最大／最小，各組 ≥ 10 局）：{A[0]} {tier_gap(base, bot)}，{A[1]} {tier_gap(new, bot)}",
                f"\n#### {bot}：大型軍團比例", big_share(base, new, bot),
                f"\n#### {bot}：弱勢局", weak_groups(base, new, bot)]
    out += ["\n#### 成長門", growth_table(base, new), "\n#### Boss 戰與不閃避對照", boss_table(base, new),
            "\n#### 登場 ≥ 300 人的 Boss 戰（閃避與不閃避）", strong_table(base, new),
            f"\n#### 金色外框（{A[1]}；通過前一步，兩種規則）", pacing_detail.gold_table(new)]
    print("\n".join(out))


if __name__ == "__main__":
    main(sys.argv[1:])
