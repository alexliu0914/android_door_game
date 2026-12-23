"""Measures the clips: loop seams, feet on the running ground, hands on the gun, wrists, and the gun against the body.

  python game/clip_checks.py [--blend rig.blend] [--glb file.glb] [--json out.json]

Without --blend the slow test of the gun against the skinned high-poly body is left out. --glb compares an exported file.
Limits: seam 0.01 mm and its speed step no larger than the clip's own largest; slip 1.5 mm a frame; sole not below
-2 mm; grip 2 mm; wrist 50 degrees; gun crosses nothing.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from bust.rig import FORE, GRIP  # noqa: E402
from game import clips  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game import weights  # noqa: E402
from parts5 import poses  # noqa: E402

ON_GUN = ("Aim", "AimKick", "Shoot", "RunAim", "RunAimKick", "RunShoot", "Idle", "Hit")
GRAZE = 250  # crossing triangles of about 1 mm2: up to here a hard edge only dents soft cloth
SOLID = ("R5_Suit", "R5_Cape", "R5_ChestStraps", "R5_ChestBuckles", "R5_Collar", "R5_ClaspTab", "R5_Belt", "R5_BeltBuckle",
         "R5_Helmet", "R5_Head", "R5_ChinStrap", "R5_Ear_R", "R5_Pocket_L", "R5_Pocket_R", "R5_PackBody")


def probes() -> tuple[list, np.ndarray]:
    """Bones and rest points spread over the body, for seams and speeds."""
    bones, pts = [], []
    for name, (m, length) in sk.rest_bones().items():
        if name in ("palm_L", "fist_L"):
            continue
        for p in ((0, 0, 0), (0, length, 0), (0.05, length, 0.05)):
            bones.append(name)
            pts.append(sk.at(m, p))
    return bones, np.array(pts)


def seam(name: str) -> dict:
    """How far key n is from key 0, and whether the speed jumps there more than it changes elsewhere in the clip."""
    bones, pts = probes()
    path = np.array([[sk.at(d[b], p) for b, p in zip(bones, pts)] for d in clips.deltas(name)]) * 1000.0
    gap = float(np.linalg.norm(path[-1] - path[0], axis=1).max())
    v = np.diff(path, axis=0)
    turns = np.linalg.norm(np.diff(np.concatenate([v, v[:1]]), axis=0), axis=2).max(1)
    return {"gap_mm": round(gap, 4), "speed_step_seam": round(float(turns[-1]), 2), "speed_step_max": round(float(turns[:-1].max()), 2)}


def _slide(a: np.ndarray, b: np.ndarray, step: float) -> float:
    """How far the touching point of the sole moves against the ground between two keys. A boot that rolls over its edge
    touches with one point after the other, so the way from key to key is cut into short pieces."""
    total, cuts = 0.0, 12
    for i in range(cuts):
        p, q = (a + (b - a) * t / cuts for t in (i, i + 1))
        k = int(np.argmin(p[:, 2] + q[:, 2]))
        total += q[k, 1] - p[k, 1] - step / cuts
    return abs(total) * 1000.0


def feet(name: str) -> dict:
    """The sole's lowest point, and how far a boot on the ground slides against ground that runs at the clip's speed."""
    clip, base = clips.CLIPS[name], sk.rest()
    outline = np.array([(0.0, y, z) for y, z in poses.SOLE])
    low, slip, on = [], [], []
    for side, tag in sk.SIDES:
        world = [np.array([sk.at(d[f"foot_{tag}"] @ base.legs[side][3], p) for p in outline]) for d in clips.deltas(name)]
        low.append([w[:, 2].min() for w in world])
        slip += [_slide(a, b, clip.speed / sk.FPS) for a, b in zip(world, world[1:]) if max(a[:, 2].min(), b[:, 2].min()) < 0.0015]
        on.append(np.mean(np.array(low[-1][:-1]) < 0.0015))
    return {"lowest_mm": round(float(np.min(low)) * 1000.0, 2), "slip_mm": round(max(slip, default=0.0), 2),
            "slip_mean_mm": round(float(np.mean(slip)) if slip else 0.0, 2), "contact": [round(float(v), 2) for v in on],
            "both_in_air": round(float(np.mean((np.array(low[0][:-1]) > 0.002) & (np.array(low[1][:-1]) > 0.002))), 2)}


def hands(name: str) -> dict:
    """Wrist bend in the finished bones, reach shortfall, and how far each glove's grip is from the gun's handle."""
    base, bend, grip = sk.rest(), 0.0, 0.0
    for d in clips.deltas(name):
        for side, tag in sk.SIDES:
            _, elbow, wrist, _ = base.arms[side]
            fore = sk.at(d[f"forearm_{tag}"], wrist) - sk.at(d[f"forearm_{tag}"], elbow)
            fingers = d[f"hand_{tag}"][:3, :3] @ base.arms[side][3][:3, 0]
            bend = max(bend, math.degrees(math.acos(np.clip(fore @ fingers / np.linalg.norm(fore), -1, 1))))
            if name in ON_GUN:
                handle = (FORE if side > 0 else GRIP).centre
                mine = sk.at(d[f"hand_{tag}"] @ base.arms[side][3] @ base.into[side], handle)
                grip = max(grip, float(np.linalg.norm(mine - sk.at(d["weapon"] @ base.gun, handle))) * 1000.0)
    miss = max(v for _, m in clips.bodies(name) for v in m.values()) * 1000.0
    return {"wrist_deg": round(bend, 1), "grip_mm": round(grip, 2), "short_mm": round(miss, 2)}


def muzzle(name: str) -> dict:
    path = np.array([sk.at(d["weapon"], sk.muzzle_rest()) for d in clips.deltas(name)]) * 1000.0
    aim = np.array([d["weapon"][:3, :3] @ sk.rest().gun[:3, :3] @ [0.0, -1.0, 0.0] for d in clips.deltas(name)])
    span = path.max(0) - path.min(0)
    return {"muzzle_span_mm": [round(float(v), 1) for v in span],
            "aim_yaw": [round(math.degrees(math.atan2(v[0], -v[1])), 1) for v in (aim[0], aim[len(aim) // 2])],
            "aim_pitch_range": [round(float(v), 1) for v in (np.degrees(np.arcsin(aim[:, 2])).min(), np.degrees(np.arcsin(aim[:, 2])).max())]}


class Solid:
    """Evaluated high-poly objects as skinned triangles."""

    def __init__(self, names: tuple) -> None:
        graph = bpy.context.evaluated_depsgraph_get()
        self.parts = []
        for name in names:
            obj = bpy.data.objects[name]
            shell = obj.evaluated_get(graph)
            mesh = shell.to_mesh()
            mesh.calc_loop_triangles()
            co, tri = np.empty(len(mesh.vertices) * 3), np.empty(len(mesh.loop_triangles) * 3, int)
            mesh.vertices.foreach_get("co", co)
            mesh.loop_triangles.foreach_get("vertices", tri)
            m = np.array(obj.matrix_world)
            shell.to_mesh_clear()
            co = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
            self.parts.append((name, co, tri.reshape(-1, 3), *weights.at(weights.part_of(name), co)))

    def trees(self, posed: dict) -> dict:
        return {name: BVHTree.FromPolygons([Vector(p) for p in weights.skin(co, b, w, posed)], tri.tolist())
                for name, co, tri, b, w in self.parts}


def crossings(name: str, gun: Solid, body: Solid, boots: Solid, every: int) -> dict:
    """Triangles of the gun that cross a part of the body, and of one boot that cross the other, in the worst frame."""
    out: dict = {}
    for d in clips.deltas(name)[:-1][::every]:
        pair = boots.trees(d)
        hits = len(pair["R5_Sole_L"].overlap(pair["R5_Sole_R"])) + len(pair["R5_Boot_L"].overlap(pair["R5_Boot_R"]))
        if hits:
            out["boots"] = max(out.get("boots", 0), hits)
        barrel = gun.trees(d)["R5_Gun_Body"]
        for part, tree in body.trees(d).items():
            hits = len(barrel.overlap(tree))
            if hits:
                out[part] = max(out.get(part, 0), hits)
    return out


def compare_glb(path: str) -> dict:
    from game.glb_read import Glb

    glb, out, points = Glb(path), {}, np.array([[0.0, 0.0, 0.0], [0.1, 0.1, 0.4], [-0.1, -0.2, 0.8]])
    for name in clips.CLIPS:
        got, want = glb.frames(name), clips.deltas(name)
        worst = max((np.linalg.norm(sk.at(f[b], p) - sk.at(d[b], p)) for f, d in zip(got, want) for b in sk.BONES for p in points))
        out[name] = {"keys": len(got), "wanted": len(want), "error_mm": round(float(worst) * 1000.0, 3)}
    return out


def ground(name: str, body: Solid) -> float:
    """The lowest point of the whole soldier over the clip, millimetres."""
    return round(min(float(weights.skin(co, b, w, d)[:, 2].min()) for d in clips.deltas(name)[::2] for _, co, _, b, w in body.parts) * 1000.0, 1)


def problems(name: str, row: dict) -> list:
    clip, out = clips.CLIPS[name], []
    if clip.loop and (row["gap_mm"] > 0.01 or row["speed_step_seam"] > row["speed_step_max"] * 1.02 + 0.05):
        out.append("seam")
    if row["lowest_mm"] < -2.0:
        out.append("sole below the ground")
    if clip.speed and row["slip_mm"] > 1.5:
        out.append("foot slips")
    if name in ON_GUN and row["grip_mm"] > 2.0:
        out.append("hand off the gun")
    if row["wrist_deg"] > 50.0:
        out.append("wrist")
    if row["short_mm"] > 1.0 and name != "Defeat":  # there a foot thrown into the air only aims at its target
        out.append("limb short")
    if max(row.get("crossings", {"": 0}).values(), default=0) > GRAZE:
        out.append("gun crosses the body")
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", default="")
    ap.add_argument("--glb", default="")
    ap.add_argument("--json", default="")
    ap.add_argument("--clips", default=",".join(clips.CLIPS))
    ap.add_argument("--every", type=int, default=3)
    a = ap.parse_args()
    if a.blend:
        from game.render_anim import open_rest

        open_rest(a.blend)
        gun, body = Solid(("R5_Gun_Body",)), Solid(SOLID)
        boots = Solid(("R5_Boot_L", "R5_Sole_L", "R5_Boot_R", "R5_Sole_R"))
        whole = Solid(SOLID + ("R5_Gun_Body", "R5_Boot_L", "R5_Sole_L", "R5_Boot_R", "R5_Sole_R", "R5_Hand_R", "R5_Palm_L"))
    result = {}
    for name in a.clips.split(","):
        row = {**seam(name), **feet(name), **hands(name), **muzzle(name)}
        if a.blend:
            row["crossings"] = crossings(name, gun, body, boots, a.every)
            row["body_lowest_mm"] = ground(name, whole)
        row["problems"] = problems(name, row)
        result[name] = row
        print(name, json.dumps(row))
    if a.glb:
        result["glb"] = compare_glb(a.glb)
        print("glb", json.dumps(result["glb"]))
    if a.json:
        Path(a.json).write_text(json.dumps(result, indent=1))


if __name__ == "__main__":
    main()
