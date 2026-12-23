"""Final R5-1 pictures. Resumable: a picture that exists is skipped unless --force.

  python render5.py list
  python render5.py run --jobs a_pose,hold [--mode final|preview] [--force]
"""
from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bpy  # noqa: E402
from mathutils import Matrix  # noqa: E402

import r5_main as R  # noqa: E402
from bust import figure, studio  # noqa: E402

OUT = HERE / __import__("os").environ.get("R5_OUT", "final5")
MODES = {"final": (1.0, 48), "preview": (0.4, 16)}
BIG, TILE = 1600, 1200
# Angles of the concept drawing's two standing figures and its runner.
R.VIEWS.update({
    "c_front": (-24, 9, (0, 0, 0.435), 0.98), "c_back": (157, 9, (0, 0, 0.435), 0.98), "c_run": (190, 14, (0, 0, 0.435), 0.98),
})
POSE_JOBS = {
    "a_pose": [("front", BIG), ("side", BIG), ("back", BIG), ("q45", BIG), ("back45", BIG), ("game", TILE)],
    "hold": [("front", TILE), ("q45r", TILE), ("sideL", TILE), ("back45", TILE), ("c_front", TILE), ("c_back", TILE)],
    "shoot": [("front", TILE), ("q45r", TILE), ("sideL", TILE), ("back45", TILE)],
    "run_hold": [("q45r", TILE), ("sideL", TILE), ("back", TILE), ("back45", TILE), ("c_run", TILE)],
    "run_shoot": [("q45r", TILE), ("sideL", TILE), ("back", TILE), ("back45", TILE)],
}
BUST = [("bust_front", TILE), ("bust_q45", TILE), ("bust_side", TILE), ("bust_back", TILE)]
CAPE = [("cape_front", TILE), ("cape_side", TILE), ("cape_back", TILE), ("cape_back45", TILE)]
CLOSE = [("face_front", TILE), ("torso_front", TILE), ("pack_back", TILE), ("legs_q45", TILE)]
GUN = {"left": (90, 0), "right": (270, 0), "front45": (38, 18), "back45": (215, 18), "front": (0, 4), "top": (90, 78)}


def shoot(path: Path, size: int, mode: str, force: bool, camera) -> None:
    if path.exists() and not force:
        print(f"skip {path.name}")
        return
    factor, samples = MODES[mode]
    scene = bpy.context.scene
    scene.render.resolution_x = scene.render.resolution_y = int(size * factor)
    scene.cycles.samples = samples
    camera()
    t0 = time.time()
    studio.render(str(path))
    print(f"rendered {path.name} {int(size * factor)} px in {time.time() - t0:.0f} s", flush=True)


def fresh(pose: str | None, parts: list | None = None, gray: bool = False) -> list:
    figure.clear_scene()
    objects = R.build(R.poses()[pose], R.materials(gray, OUT), parts, True)
    studio.setup(samples=16, size=(400, 400), lighting="R5")
    return objects


def old_bust(blend: str, tag: str, args) -> None:
    """An earlier round's saved bust, lit and framed like R5, so only the model differs."""
    bpy.ops.wm.open_mainfile(filepath=blend)
    for obj in list(bpy.data.objects):
        if obj.type in ("LIGHT", "CAMERA") or "Backdrop" in obj.name:
            bpy.data.objects.remove(obj, do_unlink=True)
    studio.setup(samples=16, size=(400, 400), lighting="R5")
    for view, size in BUST + CAPE:
        shoot(OUT / f"{tag}_{view}.png", size, args.mode, args.force, lambda v=view: R.camera(v))


def gun(args) -> None:
    objects = fresh("hold", ["gun"])
    back = R.solve(R.poses()["hold"]).gun.inverted()
    for obj in objects:
        if obj.parent is None:
            obj.matrix_world = back @ obj.matrix_world
    bpy.context.view_layer.update()
    floor = bpy.data.objects.get("R3_Backdrop")
    if floor:
        floor.location.z = -0.115
    for name, (az, el) in GUN.items():
        shoot(OUT / f"gun_{name}.png", TILE, args.mode, args.force,
              lambda a=az, e=el: studio.camera(a, e, target=(0, -0.055, -0.01), ortho=0.36))


def poster(args) -> None:
    """One frame, three poses, one shared set of materials."""
    figure.clear_scene()
    m = R.materials(False, OUT)
    for pose, x, y, turn in (("run_hold", -0.64, 0.40, -22), ("run_shoot", 0.62, 0.44, 24), ("hold", 0.0, -0.10, 6)):
        made = R.build(R.poses()[pose], m, None, True)
        place = Matrix.Translation((x, y, 0)) @ Matrix.Rotation(-turn * 3.14159 / 180, 4, "Z")
        for obj in made:
            if obj.parent is None:
                obj.matrix_world = place @ obj.matrix_world
            obj.name = f"{pose}_{obj.name}"  # the next soldier's straps look the suit up by name
    studio.setup(samples=16, size=(400, 400), lighting="R5")
    scene = bpy.context.scene
    path = OUT / "poster.png"
    if path.exists() and not args.force:
        return
    factor, samples = MODES[args.mode]
    scene.render.resolution_x, scene.render.resolution_y = int(1800 * factor), int(1300 * factor)
    scene.cycles.samples = samples
    studio.camera(-6, 7, target=(0.02, 0.1, 0.44), lens=70.0, distance=4.35)
    studio.render(str(path))


def save_blends() -> None:
    import json

    deliver = HERE / "deliver5" / "models"
    deliver.mkdir(parents=True, exist_ok=True)
    stats = {}
    for pose in ("a_pose", "hold", "shoot", "run_hold", "run_shoot"):
        objects = fresh(pose)
        tris, verts = figure.count(objects)
        parts = {}
        for name in R.PARTS:
            mine = [o for o in objects if o["part"] == name]
            if mine:
                t, v = figure.count(mine)
                parts[name] = {"objects": len(mine), "triangles": t, "vertices": v}
        stats[pose] = {"objects": len(objects), "triangles": tris, "vertices": verts, "parts": parts}
        R.camera("q45")
        bpy.ops.file.pack_all()
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(deliver / f"R5_infantry_{pose}.blend"), compress=True)
        if pose in ("a_pose", "hold"):
            glb(objects, deliver / f"R5_infantry_{pose}.glb")
    objects = fresh("hold", ["gun"])
    glb(objects, deliver / "R5_weapon.glb")
    bpy.ops.wm.save_as_mainfile(filepath=str(deliver / "R5_weapon.blend"), compress=True)
    (deliver / "stats.json").write_text(json.dumps(stats, indent=1))
    print(json.dumps(stats["hold"]["parts"], indent=1), stats["hold"]["triangles"])


def glb(objects: list, path: Path) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), use_selection=True, export_apply=True)


JOBS = [*POSE_JOBS, "bust", "close", "clay", "r4b", "r4a", "gun", "poster", "blends"]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=["list", "run"])
    ap.add_argument("--jobs", default=",".join(JOBS))
    ap.add_argument("--mode", default="final", choices=list(MODES))
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()
    if args.what == "list":
        print(*JOBS)
        return
    OUT.mkdir(exist_ok=True)
    r4 = HERE.parent
    for job in args.jobs.split(","):
        if job in POSE_JOBS:
            todo = [(v, s) for v, s in POSE_JOBS[job] if args.force or not (OUT / f"{job}_{v}.png").exists()]
            if todo:
                fresh(job)
                for view, size in todo:
                    shoot(OUT / f"{job}_{view}.png", size, args.mode, True, lambda v=view: R.camera(v))
        elif job in ("bust", "close"):
            fresh("a_pose")
            for view, size in (BUST + CAPE if job == "bust" else CLOSE):
                shoot(OUT / f"R5_{view}.png", size, args.mode, args.force, lambda v=view: R.camera(v))
        elif job == "clay":
            fresh("a_pose", gray=True)
            for view in ("front", "side", "back"):
                shoot(OUT / f"clay_{view}.png", TILE, args.mode, args.force, lambda v=view: R.camera(v))
        elif job == "r4b":
            old_bust(str(r4 / "r4b/deliver4b/bust_R4B.blend"), "R4B", args)
        elif job == "r4a":
            old_bust(str(r4 / "r4b/final/bust_A.blend"), "R4A", args)
        elif job == "gun":
            gun(args)
        elif job == "poster":
            poster(args)
        elif job == "blends":
            save_blends()


if __name__ == "__main__":
    main()
