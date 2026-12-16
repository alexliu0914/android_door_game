"""P4-A1.5 growth figures from tools/playtest.sh runs (one JSON object per line).

Usage: python3 tools/lib/growth_report.py LABEL=runs.jsonl [LABEL=runs.jsonl ...] [--bot greedy]
Prints markdown: the army over time, milestones, sources, the growth-gate funnel and timing, and the
difficulty guards, one column per labelled file, so steps (baseline, B1, ...) compare side by side.
Lines that are not JSON (the playtest summary) are skipped, so `playtest.sh --raw` output works.
"""

import json
import statistics as st
import sys

TIMES = ["5", "10", "15", "20", "25", "30", "35", "40"]


def load(path, bot):
    runs = []
    for line in open(path, encoding="utf-8"):
        if line.startswith("{"):
            r = json.loads(line)
            if r["bot"] == bot and "army_at" in r:
                runs.append(r)
    return runs


def q(values, p):
    v = sorted(values)
    return v[min(len(v) - 1, max(0, round(p / 100 * (len(v) - 1))))]


def pct(a, b):
    return f"{100 * a / b:.0f}%" if b else "-"


def spread(values):
    if not values:
        return "-"
    return f"{q(values, 10):g} / {st.median(values):g} / {q(values, 90):g}"


def army_rows(runs):
    """Per time: alive share, total P10/P50/P90, field and reserve medians, full field share."""
    out = {}
    for t in TIMES + ["boss"]:
        if t == "boss":
            s = [(r["army_boss"]["field"], r["army_boss"]["reserve"]) for r in runs if r["army_boss"]]
        else:
            s = [tuple(r["army_at"][t]) for r in runs if t in r["army_at"]]
        if not s:
            out[t] = "-"
            continue
        total = [a + b for a, b in s]
        out[t] = (f"{pct(len(s), len(runs))} 存活；總 {spread(total)}；場上 {st.median([a for a, _ in s]):g}"
                  f"；預備 {st.median([b for _, b in s]):g}（P90 {q([b for _, b in s], 90):g}）"
                  f"；滿編 {pct(sum(a >= 300 for a, _ in s), len(s))}")
    return out


def milestones(runs):
    out = {}
    for n in ["100", "200", "300", "500", "1000"]:
        f = [r["army_first"][n] for r in runs if n in r["army_first"]]
        out[f"首次 {n} 人"] = f"{pct(len(f), len(runs))} 達到；中位 {st.median(f):.1f} s" if f else "0%"
    boss = [r["army_boss"]["field"] + r["army_boss"]["reserve"] for r in runs if r["army_boss"]]
    out["Boss 登場總兵力 平均"] = f"{st.mean(boss):.0f}" if boss else "-"
    out["Boss 登場 > 500／> 1000"] = (f"{pct(sum(b > 500 for b in boss), len(boss))} / "
                                      f"{pct(sum(b > 1000 for b in boss), len(boss))}") if boss else "-"
    return out


def sources(runs):
    total = {}
    for r in runs:
        for k, v in r["sources"].items():
            if k != "lost":
                total[k] = total.get(k, 0.0) + v
    positive = sum(v for v in total.values() if v > 0)
    return "、".join(f"{k} {pct(v, positive)}" for k, v in sorted(total.items(), key=lambda x: -x[1]) if v > 0)


def funnel(runs):
    """Growth soldier gates: appeared, shot at, chosen, positive when passed, filled; with timing
    shares over every gate with a shooting window (successes and failures together)."""
    g = [x for r in runs for x in r["growth_gates"] if x["effect"] == "COUNT"]
    # Rows the boss cleared, or that never arrived before the run ended, were never a choice.
    passed = [x for x in g if not x.get("cleared", False) and not x.get("unfinished", False)]
    shot = [x for x in passed if x["shot"]]
    chosen = [x for x in passed if x["chosen"]]
    neg = [x for x in chosen if x["start"] < 0]
    out = {
        "成長人數門 出現／所在排被通過／被射擊／被選": (
            f"{len(g)} / {len(passed)} / {len(shot)} ({pct(len(shot), len(passed))})"
            f" / {len(chosen)} ({pct(len(chosen), len(passed))})"),
        "被選中、起始為負的：轉正": pct(sum(x.get("value", 0) > 0 for x in neg), len(neg)),
        "被選中的：填滿": pct(sum("top_share" in x for x in chosen), len(chosen)),
        "被選中的：超過安全門": pct(sum("beat_share" in x for x in chosen), len(chosen)),
    }
    windowed = [x for x in chosen if "window" in x]
    for name, label in (("pos", "轉正"), ("beat", "超過安全門"), ("top", "填滿")):
        v = [x[name + "_share"] for x in windowed if name + "_share" in x]
        out[f"{label}時間占窗口（達成者 P10/P50/P90）"] = (
            f"{spread([round(a, 2) for a in v])}；達成 {pct(len(v), len(windowed))}") if v else "-"
    ratio = [x["top_gain"] / x["safe"] for x in g
             if x.get("safe") not in (None, 0) and x.get("top_gain") is not None and x["safe"] > 0]
    out["最高收益 ÷ 安全門（P10/P50/P90）"] = spread([round(a, 1) for a in ratio])
    starts = [x["start"] / max(x["total"], 1) for x in g if x["start"] < 0]
    out["起始負數 ÷ 當時總兵力（P10/P50/最低）"] = (
        f"{q(starts, 10):.2f} / {st.median(starts):.2f} / {min(starts):.2f}") if starts else "-"
    return out


ROW_NAMES = {
    "count": "普通安全人數門", "multiply": "安全倍率門", "unit": "兵種門", "sealed": "封印人數門",
    "growth": "雙成長門", "bonus+bonus": "加成門（ATK、SPD）", "negative": "負數人數門（成長倍率門旁）",
}


def by_row(runs):
    """P4-A1.5 review: growth soldier gates by what stands beside them, each kind apart. Ratio is
    the generator's own: the gate's top as soldiers over the row's comparable safe gain, both when
    the row appeared (rows with no comparable gate have none)."""
    g = [x for r in runs for x in r["growth_gates"]
         if x["effect"] == "COUNT" and not x.get("cleared") and not x.get("unfinished")]
    out = {}
    rows = {}
    for x in g:
        rows.setdefault(x.get("row", ""), []).append(x)
    for row, xs in sorted(rows.items(), key=lambda kv: -len(kv[1])):
        chosen = [x for x in xs if x["chosen"]]
        filled = [x for x in chosen if "top_share" in x]
        ratios = [x["max_sim"] / x["cmp_sim"] for x in xs
                  if x.get("cmp_sim") is not None and x.get("max_sim") is not None and x["cmp_sim"] > 0]
        plain = [x["top_gain"] / x["safe"] for x in xs
                 if x.get("safe") is not None and x.get("top_gain") is not None and x["safe"] > 0]
        line = f"{len(xs)} 扇；被選 {pct(len(chosen), len(xs))}，被選的填滿 {pct(len(filled), len(chosen))}"
        if ratios:
            line += (f"；最高 ÷ 可比較安全：< 1 {pct(sum(r < 0.999 for r in ratios), len(ratios))}、"
                     f"= 1 {pct(sum(abs(r - 1) <= 0.001 for r in ratios), len(ratios))}、"
                     f"1～1.5 {pct(sum(1.001 < r <= 1.5 for r in ratios), len(ratios))}、"
                     f"1.5～1.8 {pct(sum(1.5 < r < 1.795 for r in ratios), len(ratios))}、"
                     f"1.8～2.5 {pct(sum(1.795 <= r <= 2.505 for r in ratios), len(ratios))}、"
                     f"> 2.5 {pct(sum(r > 2.505 for r in ratios), len(ratios))}")
        elif plain:
            line += (f"；無可比較安全門。最高 ÷ 旁邊的門（生成時）：< 1 {pct(sum(r < 0.999 for r in plain), len(plain))}、"
                     f"中位 {st.median(plain):.2f}")
        else:
            line += "；無可比較安全門"
        out[ROW_NAMES.get(row, row or "（單門）")] = line
    return out


def guards(runs):
    out = {}
    for t in ("15", "20", "30"):
        out[f"{t} 秒存活率"] = pct(sum(t in r["army_at"] for r in runs), len(runs))
    reached = [r for r in runs if r["boss_power"] >= 0]
    out["Boss 到達率"] = pct(len(reached), len(runs))
    out["Boss 戰勝率"] = pct(sum(r["won"] for r in reached), len(reached))
    out["整局勝率"] = pct(sum(r["won"] for r in runs), len(runs))
    b = [r["boss_seconds"] for r in reached]
    out["Boss 戰時間 中位／P90"] = f"{st.median(b):.1f} / {q(b, 90):.1f}" if b else "-"
    out["進 Boss 場上／預備（中位）"] = (
        f"{st.median([r['army_boss']['field'] for r in reached]):g} / "
        f"{st.median([r['army_boss']['reserve'] for r in reached]):g}") if reached else "-"
    return out


def table(title, columns):
    keys = list(columns[0][1].keys())
    print(f"\n#### {title}\n")
    print("| 指標 | " + " | ".join(c[0] for c in columns) + " |")
    print("| --- |" + " --- |" * len(columns))
    for k in keys:
        print(f"| {k} | " + " | ".join(str(c[1].get(k, "-")) for c in columns) + " |")


def main(argv):
    bot = "greedy"
    paths = []
    args = list(argv)
    while args:
        a = args.pop(0)
        if a == "--bot":
            bot = args.pop(0)
        else:
            paths.append(a.partition("="))
    files = [(label, load(path, bot)) for label, _, path in paths]
    if not files or any(not runs for _, runs in files):
        print("growth_report: no runs with growth figures")
        return 1
    print(f"### {bot}（" + "、".join(f"{label} {len(runs)} 局" for label, runs in files) + "）")
    table("兵力（存活局：總兵力 P10 / P50 / P90）", [(label, army_rows(runs)) for label, runs in files])
    table("里程碑", [(label, milestones(runs)) for label, runs in files])
    table("增員來源", [(label, {"正收益占比": sources(runs)}) for label, runs in files])
    table("成長門", [(label, funnel(runs)) for label, runs in files])
    table("成長人數門的同排類型", [(label, by_row(runs)) for label, runs in files])
    table("難度保護", [(label, guards(runs)) for label, runs in files])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
