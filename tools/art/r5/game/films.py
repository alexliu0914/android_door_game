"""Every film, picture sheet and the relative cost table of the R5 prototype, from the real engine.

    python tools/art/r5/game/films.py [--out DIR] [--only idle,ride_island,...] [--jobs 4] [--redraw]

Needs Godot (tools/install_godot.sh), Xvfb, ffmpeg, Pillow and a font with Chinese signs. All frames
come from r5_preview.tscn on a software renderer (films_driver.gd): the pictures are right, their
speed says nothing about a phone. Everything takes roughly an hour on four free cores.
Captures are kept in DIR/shots and used again unless --redraw is given or their settings changed;
after a change of the models or the scripts of the prototype, use --redraw.
Set GODOT for another engine and R5_LOCK for a lock file shared with other users of the checkout.
"""

import argparse
import os
import shutil
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from films_make import ROOT, capture, godot, make_cost, make_film, make_sheet, shot

PHONE = (1080, 2316)
CLOSE = (1080, 1420)
MODES = {"baseline": "Baseline 全數", "c2": "C2", "c4": "C4"}
MODELS = {"r2": "R2 Standard", "lite": "R5 Lite", "standard": "R5 Standard"}
ENVS = {"island": "海島跑道", "lane": "正式跑道"}


def growth():
    """1 to 300 in gates of the game's kind, then losses with refills all the way to 30."""
    out = [(1.0 + k * 0.3, "add", 1) for k in range(9)]
    out += [(4.7, "add", 10), (5.7, "add", 10)]
    out += [(7.0, "add", 20), (8.0, "add", 50)]
    out += [(9.7, "add", 80), (11.0, "add", 120)]
    # 300 to 200: 18 fall and 6 come back every second for a little more than eight seconds.
    out += [(13.0 + k / 18, "scatter" if k % 4 == 3 else "front", 1) for k in range(150)]
    out += [(13.0 + k / 6, "add", 1) for k in range(50)]
    # 200 to 30, with a trickle that cannot keep up.
    out += [(22.5 + k * 0.1, "scatter" if k % 3 == 2 else "front", 5) for k in range(38)]
    out += [(22.6 + k * 0.2, "add", 1) for k in range(20)]
    return out


def ride():
    """Gate, boss charge, boss jump, then the busy scene, which is where the robots are."""
    return [
        (0.0, "play", "gate"),
        (8.0, "play", "boss_charge"),
        (15.0, "play", "boss_jump"),
        (22.0, "busy", 0),
    ]


def ride_part(fact):
    """What is played now. The busy scene is the performance test's: nobody falls in it."""
    parts = [(22.0, "忙碌場面：敵人、數字門、Boss 同時（無傷亡）"), (15.0, "Boss 跳躍")]
    parts += [(8.0, "Boss 衝撞"), (0.0, "數字門")]
    return next(words for start, words in parts if fact["t"] >= start)


GROW = [(2.5, "add", 70), (5.0, "add", 100), (5.6, "add", 100)]
CLIPS = {
    "Idle": ("待機", 4.8),
    "Run": ("跑步", 5.0),
    "Shoot": ("站立射擊", 5.0),
    "RunShoot": ("邊跑邊射", 5.0),
    "Hit": ("受擊（每 0.9 秒重播）", 5.4),
    "Defeat": ("倒地（每 2.2 秒重播）", 6.6),
}


def label_counts(fact):
    return "真實 %d 人　畫出 %d 人" % (fact["real"], fact["figures"])


def label_camera(fact, mode):
    tall = "士兵高 %.0f px" % fact["pixels"]
    if mode != "c4":
        return "遊戲鏡頭 %.0f 度　%s" % (fact["pitch"], tall)
    size = (fact["pitch"], fact["wish"], fact["applied"], tall)
    return "%.0f 度　要求 ×%.2f 實際 ×%.2f　%s" % size


def panel(cap, title, width, labels=None, crop=None):
    """labels(fact) -> lines under the title. crop: (top, height) as shares of the capture."""
    return {"shot": cap, "title": title, "width": width, "labels": labels, "crop": crop}


def films():
    """name -> (title, columns, panels)."""
    out = {}
    for clip, (words, seconds) in CLIPS.items():
        near = dict(model="standard", count=1, mode="c2", clip=clip, msaa=4, seconds=seconds)
        # Somebody lying down is longer than somebody standing is tall.
        away = 2.7 if clip == "Defeat" else 2.1
        front = shot(clip + "_front", CLOSE, orbit="35,%s,1.05" % away, **near)
        back = shot(clip + "_back", CLOSE, orbit="215,%s,1.15" % away, **near)
        far = dict(near, count=30, msaa=2)
        game = shot(clip + "_game", PHONE, **far)
        out[clip.lower()] = (
            "%s %s　R5 Standard" % (clip, words),
            3,
            [
                panel(front, "前側近景　1 人", 704),
                panel(back, "後側近景　1 人", 704),
                panel(game, "遊戲鏡頭 C2", 470, label_counts),
            ],
        )
    near = dict(model="standard", count=1, mode="c2", clip="RunShoot", msaa=4, seconds=5.0)
    views = [("正面", 0, 0.9), ("側面", 90, 0.9), ("背面", 180, 1.1)]
    cells = [
        panel(shot("around_%d" % yaw, (960, 960), orbit="%d,2.5,%s" % (yaw, up), **near), word, 640)
        for word, yaw, up in views
    ]
    game = shot("RunShoot_game", PHONE, **dict(near, count=30, msaa=2))
    whole = panel(game, "遊戲鏡頭 C2（裁切）", 640, label_counts, (0.48, 1080 / 2316))
    out["runshoot_views"] = ("RunShoot 四個視角　R5 Standard", 2, cells + [whole])

    # The long films are drawn as the app starts, without anti-aliasing: at the size of the phone and
    # then made smaller they look the same as with it, and on this renderer it costs many times more.
    def mode_panel(name, mode, width=540, **options):
        settings = dict(model="standard", env="island", mode=mode, msaa=0)
        settings.update(options)
        cap = shot("%s_%s" % (name, mode), PHONE, **settings)
        words = lambda f, m=mode: [label_counts(f), label_camera(f, m)]
        return panel(cap, MODES[mode], width, words)

    out["modes"] = (
        "三種顯示模式　30 → 100 → 300 人　海島　R5 Standard",
        3,
        [mode_panel("modes", m, seconds=8.4, count=30, events=GROW, msaa=2) for m in MODES],
    )
    out["growth_losses"] = (
        "擴編 1→10→30→100→300，再邊陣亡邊補兵 300→200→30　海島　R5 Standard",
        2,
        [
            mode_panel("growth", m, 640, seconds=28.5, count=1, warm=30, events=growth())
            for m in ("c2", "c4")
        ],
    )
    for env, words in ENVS.items():
        ridden = mode_panel(
            "ride_" + env, "c4", 720, seconds=30.0, count=60, env=env, events=ride()
        )
        ridden["labels"] = lambda f: [ride_part(f), label_counts(f), label_camera(f, "c4")]
        out["ride_" + env] = (
            "%s　數字門、Boss 衝撞、Boss 跳躍、敵人　C4　R5 Standard" % words,
            1,
            [ridden],
        )
    edges = [("wall_left", "壓左牆"), ("wall_right", "壓右牆"), ("slides", "快速左右移動")]
    out["edges"] = (
        "邊界與快速移動　C2　海島　R5 Standard",
        3,
        [
            panel(
                shot(
                    "edge_" + which, PHONE, 7.0, warm=0, msaa=0,
                    model="standard", env="island", mode="c2", scenario=which,
                ),
                words, 540, lambda f: [label_counts(f), "軍團中心 x %+.2f m" % f["squad_x"]],
            )
            for which, words in edges
        ],
    )
    out["models"] = (
        "模型比較　100 人　C2　海島　RunShoot",
        3,
        [
            panel(
                shot(
                    "models_" + m, PHONE, 5.0, model=m, env="island", mode="c2", count=100, msaa=2
                ),
                words, 540, label_counts,
            )
            for m, words in MODELS.items()
        ],
    )
    return out


def pictures():
    """name -> (title, columns, panels), every capture a single frame."""
    out = {}
    base = dict(model="standard", still=True, msaa=2)
    for env, words in ENVS.items():
        cells = []
        for n in (30, 100, 300):
            for mode in MODES:
                name = "pic_%s_%s_%d" % (env, mode, n)
                cap = shot(name, PHONE, env=env, mode=mode, count=n, **base)
                lines = lambda f, m=mode: [label_counts(f), label_camera(f, m)]
                cells.append(panel(cap, MODES[mode], 540, lines))
        out["sheet_modes_" + env] = ("三種顯示模式　30、100、300 人　%s　（士兵高以 1080 寬螢幕計）" % words, 3, cells)
    words = lambda f: [label_counts(f), label_camera(f, "c4")]
    out["sheet_pitch"] = (
        "C4 俯角 32、36、38、40 度　100 人",
        4,
        [
            panel(
                shot("pic_pitch_%d" % p, PHONE, env="island", mode="c4", count=100, pitch=p, **base),
                "C4 %d 度" % p, 540, words,
            )
            for p in (32, 36, 38, 40)
        ],
    )
    out["sheet_factor"] = (
        "C4 放大倍率 +0、+15、+20、+25、+30%　300 人　38 度",
        5,
        [
            panel(
                shot(
                    "pic_factor_%d" % k, PHONE, env="island", mode="c4", count=300,
                    factor=1 + k / 100, **base
                ),
                "要求 +%d%%" % k, 540,
                lambda f: [label_counts(f), "實際 +%.0f%%（上限 +%.0f%%）　士兵高 %.0f px"
                           % (f["applied"] * 100 - 100, f["most"] * 100 - 100, f["pixels"])],
            )
            for k in (0, 15, 20, 25, 30)
        ],
    )
    out["sheet_overlay"] = (
        "碰撞顯示　橘：真實士兵與外圍　藍：畫出的士兵與外圍",
        3,
        [
            panel(
                shot("pic_overlay_" + m, PHONE, env="island", mode=m, count=300, overlay=True, **base),
                MODES[m], 720,
                lambda f: [label_counts(f), "位置誤差　平均 %.2f m　最大 %.2f m" % tuple(f["error"])],
            )
            for m in MODES
        ],
    )
    cells = []
    for m, words in MODELS.items():
        common = dict(model=m, env="island", mode="c2", still=True, msaa=2)
        cap = shot("pic_model_" + m, PHONE, count=100, **common)
        cells.append(panel(cap, words, 640, label_counts))
    for yaw in (35, 215):
        for m, words in MODELS.items():
            common = dict(model=m, env="island", mode="c2", still=True, count=1, msaa=4)
            cap = shot(
                "pic_near_%s_%d" % (m, yaw), CLOSE, orbit="%d,2.1,1.1" % yaw, **common
            )
            cells.append(panel(cap, words + "　近景", 640))
    out["sheet_models"] = ("模型比較　100 人（C2）與近景", 3, cells)
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", type=Path, default=ROOT / "build/r5_films")
    parser.add_argument("--only", default="", help="names, comma separated; 'list' shows them")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--redraw", action="store_true")
    options = parser.parse_args()
    out = options.out.resolve()
    all_films, all_sheets = films(), pictures()
    names = [*all_films, *all_sheets, "cost"]
    if options.only == "list":
        print("\n".join(names))
        return
    only = options.only.split(",") if options.only else names
    unknown = [n for n in only if n not in names]
    if unknown:
        sys.exit("unknown: " + ", ".join(unknown))
    (out / "shots").mkdir(parents=True, exist_ok=True)
    boards = {**all_films, **all_sheets}
    jobs = {}
    for name in only:
        for cell in boards[name][2] if name in boards else []:
            jobs[cell["shot"]["name"]] = cell["shot"]
    if options.redraw:
        for name in jobs:
            shutil.rmtree(out / "shots" / name, ignore_errors=True)
    engine = godot()
    with ThreadPoolExecutor(options.jobs) as pool:
        threads = max(1, (os.cpu_count() or 4) // options.jobs)
        list(pool.map(lambda job: capture(job, out, engine, threads), jobs.values()))
    for name in only:
        if name in all_films:
            make_film(name, all_films[name], out)
        elif name in all_sheets:
            make_sheet(name, all_sheets[name], out)
        else:
            make_cost(out, engine)


if __name__ == "__main__":
    main()
