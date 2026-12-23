"""R5 full figure: assembles the soldier from part modules in a pose and renders views.

  python r5_main.py --pose a_pose --views front,side,back --mode preview --out out/me [--parts suit,cape]
                    [--gray] [--strict] [--light A|B] [--sheet out.jpg --refs ref/a.jpg,ref/b.jpg]

Part modules live in parts5/<name>.py and expose build(mats, rig) -> list of objects. While a
module is missing or broken its old R4B/R3 stand-in is used (a "STANDIN" line says so); --strict
raises instead.
"""
from __future__ import annotations

import argparse
import importlib
import json
import sys
import time
import traceback
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from bust import body, eye_tex, face, figure, gear, head, mats, studio, weapon  # noqa: E402
from bust.rig import solve  # noqa: E402
from bust.styles import STYLES  # noqa: E402

MODES = {"draft": (400, 12), "preview": (640, 20), "mid": (900, 24), "final": (1800, 80)}
# name: (azimuth, elevation, (target x, y, z), ortho height in metres, or None for the game view)
# azimuth 0 front, 90 the character's left side (faces left in the picture), 180 back, 270 right side.
VIEWS = {
    "front": (0, 2, (0, 0, 0.435), 0.96), "side": (270, 2, (0, 0, 0.435), 0.96),
    "sideL": (90, 2, (0, 0, 0.435), 0.96), "back": (180, 2, (0, 0, 0.435), 0.96),
    "q45": (38, 6, (0, 0, 0.435), 0.96), "q45r": (-38, 6, (0, 0, 0.435), 0.96),
    "back45": (145, 8, (0, 0, 0.435), 0.96), "back45r": (215, 8, (0, 0, 0.435), 0.96),
    "game": (180, 32, (0, 0, 0.42), None),
    "bust_front": (0, 2, (0, -0.01, 0.627), 0.56), "bust_side": (270, 2, (0, -0.01, 0.627), 0.56),
    "bust_back": (180, 4, (0, -0.01, 0.612), 0.56), "bust_q45": (38, 4, (0, -0.01, 0.627), 0.56),
    "bust_back45": (145, 8, (0, -0.01, 0.612), 0.56),
    "cape_front": (0, 4, (0, 0, 0.49), 0.36), "cape_side": (270, 4, (0, 0.02, 0.49), 0.36),
    "cape_back": (180, 6, (0, 0, 0.48), 0.36), "cape_q45": (40, 14, (0, 0, 0.49), 0.38),
    "cape_back45": (145, 14, (0, 0, 0.48), 0.38), "cape_top": (180, 60, (0, 0, 0.50), 0.42),
    "torso_front": (0, 2, (0, 0, 0.42), 0.32), "pack_back": (180, 2, (0, 0, 0.40), 0.32),
    "pack_side": (270, 2, (0, 0.05, 0.42), 0.34),
    "legs_front": (0, 2, (0, 0, 0.17), 0.40), "legs_side": (270, 2, (0, 0, 0.17), 0.40),
    "legs_back": (180, 2, (0, 0, 0.17), 0.40), "legs_q45": (38, 10, (0, 0, 0.17), 0.42),
    "sole": (180, -40, (0, 0, 0.12), 0.42),
    "hands_front": (0, 4, (0, -0.08, 0.42), 0.44), "hands_q45": (38, 8, (0, -0.08, 0.42), 0.44),
    "hands_q45r": (-38, 8, (0, -0.08, 0.42), 0.44), "hands_side": (270, 4, (0, -0.08, 0.42), 0.44),
    "hands_sideL": (90, 4, (0, -0.08, 0.42), 0.44), "hands_top": (0, 60, (0, -0.08, 0.42), 0.44),
    "face_front": (0, 0, (0, 0, 0.644), 0.22), "face_q45": (42, 0, (0.03, -0.10, 0.644), 0.22),
    "face_side": (90, 0, (0, -0.12, 0.644), 0.22), "face_low": (-14, -3, (0, -0.10, 0.60), 0.18),
}


def _style():
    return STYLES["R5"] if "R5" in STYLES else STYLES["R4B"]


def _flat(made) -> list:
    out = []
    for item in made if isinstance(made, (list, tuple)) else [made]:
        out.extend(_flat(item) if isinstance(item, (list, tuple)) else [item])
    return out


def _old_suit(m, r):
    legs = [body.build_leg(r, s, m) for s in (1, -1)]
    arms = [body.build_arm(r, s, m)[0] for s in (1, -1)]
    keep = [o for leg in legs for o in leg if "LegCuff" not in o.name]
    for leg in legs:
        for o in leg:
            if "LegCuff" in o.name:
                bpy.data.objects.remove(o, do_unlink=True)
    for o in list(bpy.data.objects):
        if o.name.startswith(("R3_Hand_", "R3_GloveCuff_")) and o.name.endswith(("L", "R")) and o.get("r5") is None:
            bpy.data.objects.remove(o, do_unlink=True)
    return [body.build_torso(m, r.torso), body.build_collar(m, r.torso), body.build_seam(m, r.torso), keep, arms]


def _old_hands(m, r):
    made = [body.build_arm(r, s, m) for s in (1, -1)]
    out = []
    for sleeve, cuff, hand in made:
        bpy.data.objects.remove(sleeve, do_unlink=True)
        cuff["r5"] = hand["r5"] = 1
        out += [cuff, hand]
    return out


def _old_boots(m, r):
    out = []
    for s in (1, -1):
        for o in body.build_leg(r, s, m):
            if "LegCuff" in o.name:
                out.append(o)
            else:
                bpy.data.objects.remove(o, do_unlink=True)
        out += body.build_boot(r, s, m)
    return out


def _old_head(m, r):
    st = _style()
    return [face.build_head(st, m, r.head), face.build_eyes(st, m, r.head), face.build_mouth(st, m, r.head),
            face.build_brows(st, m, r.head), head.build_hair(m, r.head, st), head.build_helmet(m, r.head),
            head.build_ears(m, r.head)]


# part: stand-in builder. Order matters: a later part may look at earlier objects by name.
PARTS = {
    "suit": _old_suit,
    "boots": _old_boots,
    "hands": _old_hands,
    "gun": lambda m, r: weapon.build(m, r.gun) if r.gun is not None else [],
    "pack": lambda m, r: [gear.build_belt(m, r.torso), gear.build_straps(m, r.torso), gear.build_pack(m, r.torso)],
    "cape": lambda m, r: gear.build_cape(m, r.torso, r.pose.cape_lift),
    "head": _old_head,
}


def materials(gray: bool, out: Path) -> dict:
    textures = {}
    if not gray:
        st = _style()
        for tag, side in (("L", 1), ("R", -1)):
            path = out / f"eye_{st.name}_{tag}.png"
            if not path.exists():
                eye_tex.paint(st, side, str(path))
            textures[tag] = str(path)
    return mats.make("gray" if gray else "color", textures)


def build(pose, m: dict, parts: list | None = None, strict: bool = False) -> list:
    """Builds the soldier's objects in a pose. Returns them; every object gets obj['part']."""
    rig = solve(pose)
    objects = []
    for name, standin in PARTS.items():
        if parts and name not in parts:
            continue
        try:
            made = _flat(importlib.import_module(f"parts5.{name}").build(m, rig))
        except Exception as err:  # noqa: BLE001 - another agent may be mid-edit
            if strict:
                raise
            if not isinstance(err, ModuleNotFoundError):
                traceback.print_exc()
            print(f"STANDIN {name}: {type(err).__name__}")
            made = _flat(standin(m, rig))
        for obj in made:
            obj["part"] = name
        objects += made
    return objects


def poses() -> dict:
    try:
        from parts5 import poses as p5

        return p5.POSES
    except ImportError:
        from bust import poses as p3

        return {**p3.POSES, "run_hold": p3.run(0.25), "run_shoot": p3.run(0.25)}


def camera(view: str):
    az, el, target, size = VIEWS[view]
    if size is None:
        return studio.camera(az, el, target=target, lens=340.0, distance=2.2)
    return studio.camera(az, el, target=target, ortho=size)


def sheet(paths: list, refs: list, out: str) -> None:
    """References on top, renders below, all at one height, for looking at in one go."""
    from PIL import Image

    rows = []
    for group in (refs, paths):
        ims = [Image.open(p).convert("RGB") for p in group]
        if ims:
            rows.append([i.resize((int(i.width * 560 / i.height), 560)) for i in ims])
    width = max(sum(i.width for i in row) for row in rows)
    canvas = Image.new("RGB", (width, 560 * len(rows)), "white")
    for y, row in enumerate(rows):
        x = 0
        for i in row:
            canvas.paste(i, (x, y * 560))
            x += i.width
    canvas.save(out, quality=90)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pose", default="a_pose")
    ap.add_argument("--parts", default="")
    ap.add_argument("--views", default="front,side,back")
    ap.add_argument("--mode", default="preview", choices=list(MODES))
    ap.add_argument("--out", default=str(HERE / "out"))
    ap.add_argument("--tag", default="")
    ap.add_argument("--light", default="R5")
    ap.add_argument("--gray", action="store_true")
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--sheet", default="")
    ap.add_argument("--refs", default="")
    ap.add_argument("--blend", default="", help="also save the scene to this .blend")
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    size, samples = MODES[a.mode]
    paths, times = [], {}
    for pose_name in a.pose.split(","):
        figure.clear_scene()
        t0 = time.time()
        objects = build(poses()[pose_name], materials(a.gray, out), [p for p in a.parts.split(",") if p], a.strict)
        studio.setup(samples=samples, size=(size, size), lighting=a.light)
        print(f"built {len(objects)} objects in {time.time() - t0:.1f} s", flush=True)
        for view in a.views.split(","):
            camera(view)
            t0 = time.time()
            path = out / f"{pose_name}_{view}{'_gray' if a.gray else ''}{a.tag}.png"
            studio.render(str(path))
            times[path.stem] = round(time.time() - t0, 1)
            paths.append(str(path))
            print(f"rendered {path} in {times[path.stem]} s", flush=True)
        if a.blend:
            tris, verts = figure.count(objects)
            bpy.ops.file.pack_all()
            bpy.context.preferences.filepaths.save_version = 0
            bpy.ops.wm.save_as_mainfile(filepath=a.blend.replace("{pose}", pose_name))
            print(f"stats {pose_name}: {tris} triangles {verts} vertices {len(objects)} objects")
            (out / f"stats_{pose_name}.json").write_text(json.dumps(
                {"triangles": tris, "vertices": verts, "objects": len(objects)}))
    if a.sheet:
        sheet(paths, [r for r in a.refs.split(",") if r], a.sheet)
    (out / f"times_{a.mode}{a.tag}.json").write_text(json.dumps(times, indent=1))


if __name__ == "__main__":
    main()
