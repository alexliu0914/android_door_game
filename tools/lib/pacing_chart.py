#!/usr/bin/env python3
"""P4-A4 growth curve chart (GAME_BALANCE.md 17): total soldiers over time for each version, median
line, and the P10～P90 band of the first and the last version, one panel per bot; the greedy
targets as grey boxes. Needs matplotlib (not part of tools/check.sh).

  pacing_chart.py OUT.png 名稱=RUNS.txt [名稱=RUNS.txt ...]   (two or three versions)
"""
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

from pacing_report import TIMES, boss_total, load, q, total_at  # noqa: E402

BOSS_X = 45
TARGETS = {5: (5, 12), 15: (25, 45), 20: (45, 75), 25: (75, 120), 30: (120, 180), 35: (180, 250),
           40: (240, 320), BOSS_X: (300, 450)}
## The first version, the one between (dashed, no band) and the last.
COLORS = ("#f47230", "#00a37a", "#257de0")
INK, MUTED, GRID = "#191919", "#666666", "#e5e5e5"


def curve(runs, bot):
    xs, p10, p50, p90 = [], [], [], []
    for t in TIMES + ["boss"]:
        v = [boss_total(r) if t == "boss" else total_at(r, t) for (b, _), r in runs.items() if b == bot]
        v = [x for x in v if x is not None]
        xs.append(BOSS_X if t == "boss" else int(t))
        p10.append(q(v, 10))
        p50.append(q(v, 50))
        p90.append(q(v, 90))
    return xs, p10, p50, p90


def main(out, versions):
    plt.rcParams["font.family"] = ["WenQuanYi Zen Hei", "sans-serif"]
    names = [v.split("=", 1)[0] for v in versions]
    runs = [load(v.split("=", 1)[1], 0, 10 ** 9) for v in versions]
    colors = COLORS[:1] + COLORS[1:len(runs) - 1] + COLORS[-1:]
    fig, axes = plt.subplots(1, 2, figsize=(12, 5), dpi=150)
    for ax, bot in zip(axes, ("greedy", "mediocre")):
        if bot == "greedy":
            for x, (lo, hi) in TARGETS.items():
                ax.bar(x, hi - lo, bottom=lo, width=2.2, fill=False, edgecolor="#8c8c8c", linewidth=1.2, zorder=4)
        for k, (label, color, r) in enumerate(zip(names, colors, runs)):
            xs, p10, p50, p90 = curve(r, bot)
            between = 0 < k < len(runs) - 1
            if not between:
                ax.fill_between(xs, p10, p90, color=color, alpha=0.15, linewidth=0, zorder=2)
            ax.plot(xs, p50, color=color, linewidth=2, marker="o", markersize=4, label=label, zorder=3,
                    linestyle="--" if between else "-")
            ax.annotate(f"{p50[-1]:.0f}", (xs[-1], p50[-1]), xytext=(6, 0), textcoords="offset points",
                        va="center", fontsize=9, color=INK)
        ax.set_title(f"{bot}：總兵力（場上＋預備隊）中位數與 P10～P90", fontsize=11, color=INK)
        ax.set_xticks([5, 10, 15, 20, 25, 30, 35, 40, BOSS_X])
        ax.set_xticklabels(["5", "10", "15", "20", "25", "30", "35", "40", "Boss\n登場"], color=MUTED)
        ax.set_xlabel("秒", color=MUTED)
        ax.tick_params(colors=MUTED)
        ax.grid(axis="y", color=GRID, linewidth=0.8)
        ax.set_axisbelow(True)
        for side in ("top", "right"):
            ax.spines[side].set_visible(False)
        for side in ("left", "bottom"):
            ax.spines[side].set_color(GRID)
    handles, labels = axes[0].get_legend_handles_labels()
    handles.append(plt.Rectangle((0, 0), 1, 1, fill=False, edgecolor="#8c8c8c"))
    labels.append("greedy 目標中位數範圍")
    fig.legend(handles, labels, loc="lower center", ncol=len(labels), frameon=False, fontsize=10)
    fig.tight_layout(rect=(0, 0.07, 1, 1))
    fig.savefig(out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
