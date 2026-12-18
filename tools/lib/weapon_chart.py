#!/usr/bin/env python3
"""P4-A4.5 weapon pacing chart (GAME_BALANCE.md 18): the share of runs that have reached each
weapon tier by each second, one row per bot and one panel per tier, one line per version. Every
run counts, so a run that ended before it got the tier holds the line down. Needs matplotlib
(not part of tools/check.sh).

  weapon_chart.py OUT.png 名稱=RUNS.txt [名稱=RUNS.txt ...]   (two or three versions)
"""
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

from pacing_chart import COLORS, GRID, INK, MUTED  # noqa: E402
from weapon_report import first_tier, load  # noqa: E402

BOTS = ("greedy", "mediocre")
TIERS = (1, 2, 3)
LAST_SECOND = 45


def reached(runs, tier):
    times = sorted(t for t in (first_tier(r, tier) for r in runs) if t is not None)
    xs = [0.0] + times + [LAST_SECOND]
    ys = [100.0 * k / max(len(runs), 1) for k in range(len(times) + 1)]
    return xs, ys + ys[-1:]


def main(out, versions):
    plt.rcParams["font.family"] = ["WenQuanYi Zen Hei", "sans-serif"]
    names = [v.split("=", 1)[0] for v in versions]
    runs = [load(v.split("=", 1)[1]) for v in versions]
    colors = COLORS[:1] + COLORS[1:len(runs) - 1] + COLORS[-1:]
    fig, axes = plt.subplots(len(BOTS), len(TIERS), figsize=(13, 7), dpi=150, sharex=True, sharey=True)
    for row, bot in zip(axes, BOTS):
        for ax, tier in zip(row, TIERS):
            for k, (label, color, all_runs) in enumerate(zip(names, colors, runs)):
                xs, ys = reached([r for r in all_runs if r["bot"] == bot], tier)
                between = 0 < k < len(runs) - 1
                ax.step(xs, ys, where="post", color=color, linewidth=2, label=label, linestyle="--" if between else "-")
            ax.set_title(f"{bot}：已取得 {tier} 階武器的局（%）", fontsize=11, color=INK)
            ax.set_xlim(0, LAST_SECOND)
            ax.set_ylim(0, 100)
            ax.set_xticks(range(0, LAST_SECOND + 1, 5))
            ax.tick_params(colors=MUTED)
            ax.grid(color=GRID, linewidth=0.8)
            ax.set_axisbelow(True)
            for side in ("top", "right"):
                ax.spines[side].set_visible(False)
            for side in ("left", "bottom"):
                ax.spines[side].set_color(GRID)
    for ax in axes[-1]:
        ax.set_xlabel("秒", color=MUTED)
    handles, labels = axes[0][0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="lower center", ncol=len(labels), frameon=False, fontsize=10)
    fig.tight_layout(rect=(0, 0.05, 1, 1))
    fig.savefig(out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
