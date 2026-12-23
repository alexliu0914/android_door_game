"""Compares the skinned soldier with the high-poly model rebuilt in each of the five static poses.

  python game/deform_check.py --blend rig.blend --out out/deform [--poses hold,shoot] [--no-pictures]

The armature in Blender is put in the pose and every bound object is evaluated through its Armature modifier, then
each vertex is compared with the same vertex of the model that r5_main builds for that pose. Two numbers per part:
  same    distance to the same vertex (cloth that slides along the body counts as an error)
  shape   distance to the nearest point of the rebuilt part (only a different outline counts)
Written: deform.json, and per pose a sheet with the rebuilt model above the skinned one.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import bpy
import numpy as np
from scipy.spatial import cKDTree

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import r5_main  # noqa: E402
from bust.rig import solve  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game import weights  # noqa: E402
from game.render_anim import Cloud, draw  # noqa: E402
from parts5 import poses  # noqa: E402

STATIC = ("a_pose", "hold", "shoot", "run_hold", "run_shoot")
# Group: object name starts, then the plan's targets (mean, max) in millimetres.
GROUPS = {
    "suit": (("R5_Suit",), 3.0, 12.0), "pockets": (("R5_Pocket",), 3.0, 12.0), "cape": (("R5_Cape", "R5_Clasp"), 5.0, 20.0),
    "boots": (("R5_Boot", "R5_Sole", "R5_Tread"), 2.0, 8.0), "trouser cuffs": (("R5_TrouserCuff", "R5_CuffPlug"), 2.0, 8.0),
    "gloves": (("R5_Hand",), 3.0, 17.0), "glove cuffs": (("R5_GloveCuff",), 3.0, 17.0),
    "chest straps": (("R5_Chest",), 3.0, 12.0), "belt and pack": (("R5_Belt", "R5_Pack"), 1.0, 5.0),
    "gun": (("R5_Gun",), 3.0, 17.0), "head": (("R5_",), 0.5, 1.0),
}


def points(obj, graph) -> np.ndarray:
    shell = obj.evaluated_get(graph)
    mesh = shell.to_mesh()
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    m = np.array(obj.matrix_world)
    shell.to_mesh_clear()
    return co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]


def group_of(name: str) -> str:
    return next(g for g, (starts, _, _) in GROUPS.items() if name.startswith(starts))


def rebuilt(name: str, work: Path) -> tuple[dict, Cloud]:
    """The high-poly model of a static pose: points per object, and a cloud to draw."""
    before = set(bpy.data.objects)
    made = r5_main.build(poses.POSES[name], r5_main.materials(False, work), None, True)
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    # The rebuilt objects get ".001" names, because the bound soldier already has the plain ones.
    out = {obj.name.split(".")[0]: points(obj, graph) for obj in made}
    cloud = Cloud(made)
    for obj in set(bpy.data.objects) - before:
        bpy.data.objects.remove(obj, do_unlink=True)
    return out, cloud


def compare(name: str, arm, bound: list, truth: dict) -> dict:
    sk.set_pose(arm, sk.deltas(sk.from_rig(solve(poses.POSES[name]), True)))
    graph = bpy.context.evaluated_depsgraph_get()
    left = "R5_Fist_L" if 1 not in solve(poses.POSES[name]).grips else "R5_Palm_L"
    errors: dict = {}
    for obj in bound:
        key = "R5_Hand_L" if obj.name == left else obj.name
        if key not in truth or obj.name in ("R5_Palm_L", "R5_Fist_L") and obj.name != left:
            continue
        mine = points(obj, graph)
        same = np.linalg.norm(mine - truth[key], axis=1)
        shape = cKDTree(truth[key]).query(mine)[0]
        errors.setdefault(group_of(key), []).append((same, shape))
    out = {}
    for group, rows in errors.items():
        same, shape = (np.concatenate(c) * 1000.0 for c in zip(*rows))
        out[group] = {"same_mean": round(float(same.mean()), 2), "same_max": round(float(same.max()), 1),
                      "shape_mean": round(float(shape.mean()), 2), "shape_max": round(float(shape.max()), 1)}
    return out


def pictures(name: str, truth: Cloud, skinned: Cloud, out: Path) -> None:
    from PIL import Image

    posed = sk.deltas(sk.from_rig(solve(poses.POSES[name]), True))
    still = {bone: np.eye(4) for bone in sk.BONES}
    views = ("front", "q45", "sideL", "side", "back", "game")
    rows = [np.concatenate([draw(cloud, m, v, 360) for v in views], 1) for cloud, m in ((truth, still), (skinned, posed))]
    Image.fromarray(np.concatenate(rows, 0)).save(out / f"deform_{name}.jpg", quality=88)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--poses", default=",".join(STATIC))
    ap.add_argument("--no-pictures", action="store_true")
    a = ap.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(Path(a.blend).resolve()))
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    bound = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("R5_")]
    sk.set_pose(arm, {bone: np.eye(4) for bone in sk.BONES})
    skinned = Cloud(bound)
    result = {}
    for name in a.poses.split(","):
        truth, cloud = rebuilt(name, out)
        result[name] = compare(name, arm, bound, truth)
        print(name)
        for group, e in result[name].items():
            _, mean, most = GROUPS[group]
            note = "ok" if e["same_mean"] <= mean and e["same_max"] <= most else "over the target"
            print(f"  {group:14} same {e['same_mean']:5.2f} / {e['same_max']:5.1f}   shape {e['shape_mean']:5.2f} / {e['shape_max']:5.1f}   {note}")
        if not a.no_pictures:
            pictures(name, cloud, skinned, out)
    (out / "deform.json").write_text(json.dumps(result, indent=1))


if __name__ == "__main__":
    main()
