"""Every picture and film of P4-A6.1, from the real game (capture_game.gd): docs/art/p4a6_1/README.md.

    python tools/capture/capture.py --out DIR [--old CHECKOUT_OF_V0.1.7] [--only name,...] [--jobs 2]

Needs Godot (tools/install_godot.sh), Xvfb, ffmpeg, Pillow and a font with Chinese signs. A software
renderer draws every frame, so the pictures are the game's own but their speed says nothing about a
phone; every film says so in its caption. Pictures go to DIR/shots, films to DIR/films.
--old is needed for the comparisons with v0.1.7; the capture script is copied into that checkout.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
VERSION = (ROOT / ".godot-version").read_text().strip()
GODOT = os.environ.get("GODOT", str(Path.home() / f".cache/battle-evolution/godot/{VERSION}/godot"))
FONTS = [
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
]
PHONE = "1080x2316"
FILM = "720x1544"
NOTE = "Godot 實際畫面，離線逐格算圖，不代表手機效能"


def after(kind, low, high=9.0):
    return f'since("{kind}")>{low} and since("{kind}")<{high}'


def army(field, reserve, more=""):
    return f"0:boss=1;0:army={field}/{reserve};{more}"


def stills():
    """name -> (arguments, {picture: rule}). Pictures are numbered as the hand-in list asks."""
    grow = {
        "01_one": "t>0.3 and n==1",
        "02_5": "n>=5 and " + after("GATE_PASSED", 0.8) + " or n==5 and t>5.5",
    }
    out = {"open": (dict(seed=106), grow)}
    for name, n in [("03_10", 10), ("04_30", 30), ("05_50", 50), ("06_100", 100), ("07_150", 150),
                    ("08_200", 200), ("09_300", 300)]:
        out[name] = (dict(seed=632, extra=n - 1, steer="still"), {name: f"t>0.35 and n=={n}"})
    plus = dict(seed=106, seconds=60)
    out["run"] = (plus, {
        "10_300_reserve": "n>=300 and w.reserve_count>=100 and " + after("GATE_PASSED", 0.9),
        "11_gate_plus": "n>=60 and " + after("SOLDIERS_ADDED", 0.12, 0.5),
        "12_growth_gate": "t>16 and " + after("GATE_GREW", 0.0, 0.1),
        "13_weapon": "w.weapon_tier>=1 and t>2",
        "15_enemies": "t>18 and w.enemy_count>=30 and Array(w.enemy_z).max()>-9",
    })
    mixed = "0:add=0/70;0:add=1/30;0:tier=1"
    out["mixed"] = (dict(seed=143, do=mixed, seconds=20), {"14_shotguns": "t>2.2"})
    attack = dict(seed=106, bot="greedy-nododge", seconds=30)
    fight = "0:tier=2;0:attack=%d"
    out["charge"] = (dict(attack, do=army(260, 200, fight % 1)), {
        "16_boss_charge": after("BOSS_TELEGRAPH", 0.75),
        "19_losses": after("BOSS_CHARGE_HIT", 0.3, 1.0),
        "20_delayed_refill": after("SOLDIER_LANDED", 0.0, 0.2) + " and " + after("BOSS_CHARGE_HIT", 2.3),
    })
    out["jump"] = (dict(attack, do=army(260, 200, fight % 2)), {
        "17_boss_jump": after("BOSS_JUMP_TELEGRAPH", 0.75)})
    out["smash"] = (dict(attack, do=army(260, 200, fight % 3)), {
        "18_boss_smash": after("BOSS_SMASH_TELEGRAPH", 0.6),
        "18b_boss_smash_hit": after("BOSS_SMASH_LANDED", 0.15, 1.0)})
    out["rescue"] = (dict(attack, do=army(40, 300, "0:tier=1;3:kill=300")), {
        "21_rescue": after("BOSS_RESCUE", 0.18)})
    out["rage"] = (dict(attack, do=army(300, 300, "0:tier=0;1:rage=1")), {
        "22_full_rage": "b.fully_enraged and " + after("BOSS_TELEGRAPH", 0.6)})
    out["won"] = (dict(seed=106, seconds=100), {"23_won": "w.phase==3 and over>0.6"})
    out["lost"] = (dict(seed=3107787609, bot="mediocre", seconds=100), {
        "24_lost": "w.phase==1 and over>0.9"})
    same = dict(seed=106, seconds=45)
    out["standard"] = (dict(same), {"25_standard": "t>30"})
    out["lite"] = (dict(same, quality="performance", msaa=2), {"25_lite": "t>30"})
    out["msaa_off"] = (dict(same, msaa=0), {"26_msaa_off": "t>24"})
    out["msaa_2x"] = (dict(same, msaa=2), {"26_msaa_2x": "t>24"})
    for side in ("new", "old"):
        out["versions_" + side] = (dict(same, old=side == "old"), {
            f"27_{side}_12s": "t>12", f"27_{side}_30s": "t>30", f"27_{side}_boss": "t>49"})
        out["versions_" + side][0]["seconds"] = 60
    return out


def films():
    """name -> (title, [(label, arguments)]). Without MSAA unless they say so: on the software renderer
    it costs several times the rest of the frame, and at this size it is hard to see."""
    whole = dict(seed=632, bot="greedy", seconds=100)
    grow = "0:invincible=1;" + ";".join(
        f"{t}:add=0/{n}" for t, n in
        [(1.5, 4), (3, 5), (4.5, 20), (6, 20), (7.5, 50), (9, 50), (10.5, 75), (12, 75)])
    fight = dict(seed=143, seconds=60, tail=2.5)
    return {
        "01_v017_v018": ("同 seed 完整一局：v0.1.7 與 v0.1.8（MSAA 關）", [
            ("v0.1.7", dict(whole, old=True)), ("v0.1.8", dict(whole))]),
        "02_standard": ("Standard（高畫質）完整一局", [("", dict(seed=106, msaa=2))]),
        "03_lite": ("Lite（效能模式）完整一局", [("", dict(seed=106, quality="performance"))]),
        "04_growth": ("開局到 300 人擴編（以除錯指令加人）", [
            ("", dict(seed=5, do=grow, steer="still", seconds=15))]),
        "05_steering": ("快速左右移動與貼牆（150 人）", [
            ("", dict(seed=5, extra=149, do="0:invincible=1", steer="sweep", seconds=16))]),
        "06_mixed": ("混合兵種射擊（步兵 90、霰彈兵 60）", [
            ("", dict(seed=143, do="0:add=0/89;0:add=1/60;0:tier=1", seconds=14))]),
        "07_boss_dodge": ("Boss 戰：正常閃避", [
            ("", dict(fight, bot="greedy", do=army(300, 300, "0:tier=2")))]),
        "08_boss_nododge": ("Boss 戰：完全不閃避", [
            ("", dict(fight, bot="greedy-nododge", do=army(300, 300, "0:tier=2")))]),
        "09_losses_rescue": ("大量傷亡、延遲補兵與緊急增援", [
            ("", dict(fight, bot="greedy-nododge", do=army(200, 300, "0:tier=0;9:rage=1"), seconds=36))]),
        "10_msaa": ("MSAA 關閉與 2×", [
            ("MSAA 關閉", dict(seed=106, msaa=0, seconds=32, **{"from": 20})),
            ("MSAA 2×", dict(seed=106, msaa=2, seconds=32, **{"from": 20}))]),
    }


def play(name, args, out, old, shots=None, film=None):
    args = dict(args)
    repo = Path(old) if args.pop("old", False) else ROOT
    words = [f"{k}={v}" for k, v in args.items()]
    words.append(f"out={out}")
    if shots:
        words.append("shots=" + ";".join(f"{k}:{v}" for k, v in shots.items()))
    if film:
        words.append(f"film={film}")
    command = ["xvfb-run", "-a", "-s", "-screen 0 1200x2500x24", GODOT, "--path", str(repo)]
    command += ["--audio-driver", "Dummy", "--rendering-driver", "opengl3", "--fixed-fps", "60"]
    command += ["--resolution", FILM if film else PHONE]
    command += ["--script", "res://tools/capture/capture_game.gd", "--"] + words
    # Several games at once share the processor better with one drawing thread each.
    env = dict(os.environ, LP_NUM_THREADS="1")
    done = subprocess.run(command, capture_output=True, text=True, check=False, env=env)
    lines = [x for x in (done.stdout + done.stderr).splitlines() if "capture_game" in x]
    bad = [x for x in (done.stdout + done.stderr).splitlines() if "SCRIPT ERROR" in x]
    print(f"{name}: " + " | ".join(lines + bad[:3]), flush=True)
    if done.returncode or bad:
        raise SystemExit(f"{name} failed\n{done.stderr[-2000:]}")


def make_stills(name, args, shots, out, old):
    folder = out / "shots" / name
    play(name, args, folder, old, shots=shots)
    for picture in folder.glob("*.png"):
        picture.replace(out / "shots" / picture.name)
    shutil.rmtree(folder)


def font(size):
    path = next((p for p in FONTS if Path(p).exists()), None)
    if path is None:
        raise SystemExit("no font with Chinese signs found")
    return ImageFont.truetype(path, size)


def make_film(name, title, panels, out, old):
    folders = []
    for k, (label, args) in enumerate(panels):
        folder = out / "frames" / f"{name}_{k}"
        shutil.rmtree(folder, ignore_errors=True)
        play(f"{name} {label}".strip(), dict({"msaa": 0}, **args), folder, old, film=folder / "f")
        folders.append(folder)
    width, height = (int(x) for x in FILM.split("x"))
    bar = 92
    head = Image.new("RGB", (width * len(panels), bar), (14, 18, 26))
    pen = ImageDraw.Draw(head)
    pen.text((16, 8), title, font=font(34 if len(panels) > 1 else 28), fill="white")
    pen.text((16, 56), NOTE, font=font(20), fill=(170, 180, 195))
    for k, (label, _) in enumerate(panels):
        if label:
            size = pen.textlength(label, font=font(28))
            pen.text((width * (k + 1) - size - 16, 50), label, font=font(28), fill=(255, 214, 90))
    head.save(out / "frames" / f"{name}_head.png")
    command = ["ffmpeg", "-loglevel", "error", "-y"]
    counts = [len(list((f / "f").glob("*.jpg"))) for f in folders]
    for folder in folders:
        command += ["-framerate", "30", "-i", str(folder / "f/%05d.jpg")]
    command += ["-loop", "1", "-framerate", "30", "-i", str(out / "frames" / f"{name}_head.png")]
    # The shorter of two runs waits on its last picture.
    parts = [f"[{k}:v]tpad=stop_mode=clone:stop={max(counts) - n}[p{k}]" for k, n in enumerate(counts)]
    joined = "".join(f"[p{k}]" for k in range(len(folders)))
    if len(folders) > 1:
        parts.append(f"{joined}hstack=inputs={len(folders)}[all]")
    else:
        parts.append("[p0]null[all]")
    parts.append(f"[{len(folders)}:v][all]vstack=inputs=2[v]")
    (out / "films").mkdir(parents=True, exist_ok=True)
    command += ["-filter_complex", ";".join(parts), "-map", "[v]", "-frames:v", str(max(counts))]
    command += ["-c:v", "libx264", "-crf", "21", "-preset", "medium", "-pix_fmt", "yuv420p"]
    command += ["-movflags", "+faststart", str(out / "films" / f"{name}.mp4")]
    subprocess.run(command, check=True)
    for folder in folders:
        shutil.rmtree(folder / "f")
    print(f"{name}: {max(counts)} frames", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--old")
    ap.add_argument("--only", default="")
    ap.add_argument("--jobs", type=int, default=2)
    a = ap.parse_args()
    out = a.out.resolve()
    (out / "shots").mkdir(parents=True, exist_ok=True)
    (out / "frames").mkdir(exist_ok=True)
    if a.old:
        target = Path(a.old) / "tools/capture"
        target.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / "tools/capture/capture_game.gd", target)
    wanted = [x for x in a.only.split(",") if x]
    jobs = []
    for name, (args, shots) in stills().items():
        if (not wanted or name in wanted or "stills" in wanted) and (a.old or not args.get("old")):
            jobs.append(lambda n=name, g=args, s=shots: make_stills(n, g, s, out, a.old))
    for name, (title, panels) in films().items():
        old = any(g.get("old") for _, g in panels)
        if (not wanted or name in wanted or "films" in wanted) and (a.old or not old):
            jobs.append(lambda n=name, t=title, p=panels: make_film(n, t, p, out, a.old))
    with ThreadPoolExecutor(a.jobs) as pool:
        for done in [pool.submit(j) for j in jobs]:
            done.result()
    print(json.dumps({"stills": len(list((out / "shots").glob("*.png")))}))


if __name__ == "__main__":
    sys.exit(main())
