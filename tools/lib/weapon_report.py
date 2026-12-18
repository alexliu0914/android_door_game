"""P4-A4.5 weapon pacing figures from tools/playtest.sh runs (one JSON object per line).

Usage: python3 tools/lib/weapon_report.py LABEL=runs.txt [LABEL=runs.txt ...] [--bots=greedy,mediocre]
Prints markdown per bot: outcome and army, the weapon tier at fixed times among runs still alive,
when each tier was first reached, the weapon barrels of the two opening rows, what became of every
weapon barrel by arrival time, and runs grouped by their tier at 15 s. Reads the w_* fields of
WeaponStats; lines that are not JSON (the playtest summary) are skipped, so --raw output works.
"""
import json
import sys
from collections import Counter, defaultdict

TIMES = ["5", "10", "15", "20", "25", "30"]


def load(path):
    runs = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("{"):
                runs.append(json.loads(line))
    return runs


def q(values, p):
    v = sorted(x for x in values if x is not None)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p / 100.0
    i = int(k)
    j = min(i + 1, len(v) - 1)
    return v[i] + (v[j] - v[i]) * (k - i)


def pct(n, d):
    return f"{100.0 * n / d:.1f}%（{n}/{d}）" if d else "-"


def p(n, d):
    return f"{100.0 * n / d:.1f}%" if d else "-"


def f1(x):
    return "-" if x != x else f"{x:.1f}"


def f0(x):
    return "-" if x != x else f"{x:.0f}"


def table(head, rows):
    out = ["| " + " | ".join(head) + " |", "| " + " | ".join("---" for _ in head) + " |"]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]
    return "\n".join(out)


def died_before(r, t):
    return (not r["won"]) and r["seconds"] < t


def total_at(r, t):
    a = r.get("army_at", {}).get(t)
    return None if a is None else a[0] + a[1]


def tier_at(r, t):
    return r.get("w_tier_at", {}).get(t, r.get("tier_%s" % t))


def first_tier(r, k):
    return r.get("w_first", {}).get(str(k))


def opening(r):
    return sum(1 for b in r.get("w_barrels", []) if b["row"] <= 1)


def weapon_section(name, runs):
    n = len(runs)
    out = [f"#### {name}（n={n}）", ""]
    rows = []
    for t in TIMES:
        alive = [r for r in runs if not died_before(r, int(t))]
        c = Counter(tier_at(r, t) for r in alive)
        rows.append([f"{t} 秒", len(alive)] + [pct(c.get(k, 0), len(alive)) for k in range(4)])
    out += [table(["時間", "存活局", "0 階", "1 階", "2 階", "3 階"], rows), ""]
    rows = []
    for k in (1, 2, 3):
        ts = [first_tier(r, k) for r in runs]
        got = [x for x in ts if x is not None]
        rows.append([f"{k} 階", pct(len(got), n), f1(q(got, 10)), f1(q(got, 50)), f1(q(got, 90))])
    out += [table(["首次取得", "曾取得", "P10", "P50", "P90"], rows), ""]
    oc = Counter(opening(r) for r in runs)
    out += ["開局兩排木桶的武器木桶數：" + "、".join(f"{k} 個 {pct(oc[k], n)}" for k in sorted(oc)), ""]
    no15 = sum(1 for r in runs if not died_before(r, 15) and tier_at(r, "15") == 0)
    alive15 = sum(1 for r in runs if not died_before(r, 15))
    offer15 = sum(1 for r in runs if not any(b["arrive"] <= 15 for b in r.get("w_barrels", [])))
    top10 = sum(1 for r in runs if (first_tier(r, 3) or 99) < 10)
    top5 = sum(1 for r in runs if (first_tier(r, 3) or 99) < 5)
    out += [
        f"- 15 秒仍無升級（存活）：{pct(no15, alive15)}；15 秒前完全沒有武器木桶抵達（全部局，含 15 秒前陣亡）：{pct(offer15, n)}",
        f"- 5 秒前最高階：{pct(top5, n)}；10 秒前最高階：{pct(top10, n)}",
        "",
    ]
    return out


def barrel_fate(name, runs):
    by = defaultdict(lambda: [0, 0])
    slot = defaultdict(lambda: [0, 0])
    for r in runs:
        for b in r.get("w_barrels", []):
            a = b["arrive"]
            bucket = "開局兩排" if b["row"] <= 1 else ("≤15 秒" if a <= 15 else ("≤30 秒" if a <= 30 else "> 30 秒"))
            by[bucket][0] += 1
            by[bucket][1] += int(b["broken"])
            side = "左" if b["x"] < -1.2 else ("右" if b["x"] > 1.2 else "中")
            slot[side][0] += 1
            slot[side][1] += int(b["broken"])
    rows = [[k, by[k][0], pct(by[k][1], by[k][0]), f1(by[k][0] / len(runs))] for k in ["開局兩排", "≤15 秒", "≤30 秒", "> 30 秒"]]
    out = [f"{name} 武器木桶（抵達時間）", "", table(["抵達", "數量", "打破率（分母含結束時仍在場上的）", "每局"], rows), ""]
    out += ["位置：" + "、".join(f"{k} {slot[k][0]} 個打破 {p(slot[k][1], slot[k][0])}" for k in ["左", "中", "右"]), ""]
    return out


def by_tier15(name, runs):
    rows = []
    for k in range(4):
        g = [r for r in runs if not died_before(r, 15) and tier_at(r, "15") == k]
        if not g:
            continue
        full = [r["army_first"].get("300") for r in g]
        got = [x for x in full if x is not None]
        rows.append([
            f"{k} 階", len(g), f0(q([total_at(r, "20") for r in g], 50)), f0(q([total_at(r, "30") for r in g], 50)),
            pct(len(got), len(g)), f1(q(got, 50)), pct(sum(r["won"] for r in g), len(g)),
        ])
    died = sum(1 for r in runs if died_before(r, 15))
    out = [f"{name} 依 15 秒武器階分組（15 秒仍存活；15 秒前陣亡 {died} 局另計）", ""]
    out += [table(["15 秒", "局數", "20 秒兵力 P50", "30 秒兵力 P50", "曾滿編", "首次滿編 P50", "勝率"], rows), ""]
    return out


def outcome(name, runs):
    n = len(runs)
    won = sum(r["won"] for r in runs)
    boss = [r for r in runs if r.get("boss_at", -1) >= 0]
    full = [r["army_first"].get("300") for r in runs]
    got = [x for x in full if x is not None]
    bs = [r["boss_soldiers"] for r in boss]
    bfight = [r["seconds"] - r["boss_at"] for r in boss if r["won"]]
    bwin = sum(r["won"] for r in boss)
    return [
        name, n, pct(won, n), f0(q([total_at(r, "20") for r in runs], 50)), f0(q([total_at(r, "30") for r in runs], 50)),
        f0(q([total_at(r, "40") for r in runs], 50)), pct(len(got), n), f1(q(got, 50)),
        f0(q(bs, 50)), f0(q(bs, 90)), f0(q([r["boss_lasting_power"] for r in boss], 50)), pct(bwin, len(boss)), f1(q(bfight, 50)),
    ]


def pacing(name, runs):
    n = len(runs)
    alive15 = [r for r in runs if not died_before(r, 15)]
    full = [r["army_first"].get("300") for r in runs]
    boss = [r["boss_soldiers"] for r in runs if r.get("boss_at", -1) >= 0]
    return [
        name, p(sum(1 for r in runs if tier_at(r, "5") == 3), n), p(sum(1 for r in runs if tier_at(r, "10") == 3), n),
        pct(sum(1 for r in alive15 if tier_at(r, "15") == 0), len(alive15)), f1(sum(opening(r) for r in runs) / n),
        p(sum(1 for r in runs if first_tier(r, 3) is not None), n),
        p(sum(1 for x in full if x is not None and x <= 25), n), f0(q(boss, 10)), f0(q(boss, 95)), f0(q(boss, 99)),
    ]


PACE_HEAD = ["版本", "5 秒 3 階", "10 秒 3 階", "15 秒無升級（存活）", "開局兩排武器桶／局", "曾達 3 階", "25 秒前滿編",
             "Boss 登場兵力 P10", "P95", "P99"]

OUT_HEAD = ["版本", "局數", "勝率", "20 秒 P50", "30 秒 P50", "40 秒 P50", "曾滿編", "首次滿編 P50", "Boss 登場總兵力 P50", "P90",
            "Boss 登場持久火力 P50", "Boss 戰勝率（進入 Boss）", "Boss 戰時間 P50（勝）"]


def main(argv):
    bots = ["greedy", "mediocre"]
    files = []
    for a in argv:
        if a.startswith("--bots="):
            bots = a.split("=", 1)[1].split(",")
        else:
            k, v = a.split("=", 1)
            files.append((k, load(v)))
    for bot in bots:
        sets = [(k, [r for r in runs if r["bot"] == bot]) for k, runs in files]
        sets = [(k, rs) for k, rs in sets if rs]
        if not sets:
            continue
        print(f"## {bot}\n")
        print(table(OUT_HEAD, [outcome(k, rs) for k, rs in sets]))
        print()
        print(table(PACE_HEAD, [pacing(k, rs) for k, rs in sets]))
        print()
        for k, rs in sets:
            for part in (weapon_section(k, rs), barrel_fate(k, rs), by_tier15(k, rs)):
                print("\n".join(part))


if __name__ == "__main__":
    main(sys.argv[1:])
