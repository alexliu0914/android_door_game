#!/usr/bin/env python3
"""P4-A4 growth curve chart (GAME_BALANCE.md 17): total soldiers over time, baseline against the
change, median line and P10～P90 band, one panel per bot; the greedy targets as grey bars.
Needs matplotlib (not part of tools/check.sh).

  pacing_chart.py BASE.txt NEW.txt OUT.png
"""
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

from pacing_report import TIMES, boss_total, load, q, total_at  # noqa: E402

BOSS_X = 45
TARGETS = {5: (5, 12), 15: (25, 45), 20: (45, 75), 25: (75, 120), 30: (120, 180), 35: (180, 250),
           40: (240, 320), BOSS_X: (300, 450)}
SERIES = (("v0.1.4（cap 100）", "#f47230"), ("P4-A4（cap 60）", "#257de0"))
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


def main(base_path, new_path, out):
    plt.rcParams["font.family"] = ["WenQuanYi Zen Hei", "sans-serif"]
    runs = (load(base_path, 0, 10 ** 9), load(new_path, 0, 10 ** 9))
    fig, axes = plt.subplots(1, 2, figsize=(12, 5), dpi=150)
    for ax, bot in zip(axes, ("greedy", "mediocre")):
        if bot == "greedy":
            for x, (lo, hi) in TARGETS.items():
                ax.bar(x, hi - lo, bottom=lo, width=2.2, fill=False, edgecolor="#8c8c8c", linewidth=1.2, zorder=4)
        for (label, color), r in zip(SERIES, runs):
            xs, p10, p50, p90 = curve(r, bot)
            ax.fill_between(xs, p10, p90, color=color, alpha=0.15, linewidth=0, zorder=2)
            ax.plot(xs, p50, color=color, linewidth=2, marker="o", markersize=4, label=label, zorder=3)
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
    fig.legend(handles, labels, loc="lower center", ncol=3, frameon=False, fontsize=10)
    fig.tight_layout(rect=(0, 0.07, 1, 1))
    fig.savefig(out)


if __name__ == "__main__":
    main(*sys.argv[1:4])
