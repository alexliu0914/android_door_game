"""Prints the numbers every pose has to meet, for all POSES and 8 frames of both run cycles.

  python checks/check_poses.py [--rebuild] [--tag note]

miss   how far a limb fell short of its target (mm)          must be under 3
bend   wrist bend, left and right (degrees)                  must be under 50
gap    glove to held bar: how far the nearest glove skin is from the gun's surface along the palm (mm); 0 or less touches
gun    smallest distance of the gun to torso, belt+straps+pack, cape, head (mm)
cuts   triangles of the gun that cross torso, belt+straps+pack, cape                 must all be 0
hands  smallest distance of each glove to the torso or straps (mm); a glove is soft, -3 is a light press
sole   lowest point of each boot above the ground (mm)       one must be 0, none below -0.5
--posed also builds the uniform in each pose and counts the gun's triangles that cross it or a glove cuff,
and those of one boot that cross the other (slow).
--rebuild takes the other modellers' current parts (slow); otherwise out/hands/bank.npz is reused.
"""
import importlib
import math
import sys
from pathlib import Path

import bpy  # noqa: F401
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

R5 = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(R5))
import r5_main as H  # noqa: E402
from bust import figure  # noqa: E402
from bust.rig import Pose, solve  # noqa: E402
from parts5 import gun, hands, poses  # noqa: E402

BANK = R5 / "out" / "hands" / "bank.npz"


def move(matrix, pts):
    m = np.array(matrix)
    return pts @ m[:3, :3].T + m[:3, 3]


def rebuild() -> None:
    figure.clear_scene()
    mats, rig, out = H.materials(True, R5 / "out" / "hands"), solve(Pose()), {}

    def parts(name):
        try:
            return H._flat(importlib.import_module(f"parts5.{name}").build(mats, rig))
        except Exception as err:  # noqa: BLE001 - another modeller may be mid-edit
            print(f"stand-in for {name}: {err!r}")
            return H._flat(H.PARTS[name](mats, rig))

    def bank(name, objects, matrix):
        graph = bpy.context.evaluated_depsgraph_get()
        verts, tris, count = [], [], 0
        for obj in objects:
            data = obj.evaluated_get(graph).to_mesh()
            data.calc_loop_triangles()
            v = np.array([p.co for p in data.vertices])
            verts.append(move(matrix @ obj.matrix_world, v))
            tris.append(np.array([t.vertices for t in data.loop_triangles]) + count)
            count += len(v)
        out[name + "_v"], out[name + "_t"] = np.concatenate(verts), np.concatenate(tris)

    for name in ("suit", "pack"):
        bank(name, parts(name), rig.torso.inverted())
    # The cape follows the arms, so it is taken in each kind of pose.
    for name in ("hold", "shoot", "run_hold"):
        posed = solve(poses.POSES[name])
        made = importlib.import_module("parts5.cape").build(mats, posed)
        bank("cape_" + name, [o for o in H._flat(made) if o.name.startswith("R5_Cape")], posed.torso.inverted())
    bank("head", parts("head"), rig.head.inverted())
    boots = [o for o in parts("boots") if o.name.endswith("_L") and "Cuff" not in o.name]
    bank("boot", boots, rig.legs[1][3].inverted())
    out["boot"] = out.pop("boot_v")
    np.savez(BANK, **out)


if "--rebuild" in sys.argv or not BANK.exists():
    rebuild()
bank = dict(np.load(BANK))


def tree(name, keep=None):
    v, t = bank[name + "_v"], bank[name + "_t"]
    if keep is not None:
        t = t[keep(v)[t].all(1)]
    return BVHTree.FromPolygons(v.tolist(), t.tolist())


TREES = {
    "suit": tree("suit", lambda v: (np.abs(v[:, 0]) < 0.105) & (v[:, 2] > 0.25) & (v[:, 2] < 0.50)),
    "pack": tree("pack"), **{k: tree(k) for k in ("cape_hold", "cape_shoot", "cape_run_hold")},
    "head": tree("head", lambda v: v[:, 2] < 0.70),
}
pick = np.random.default_rng(1).permutation
MESHES = gun._meshes()
GUN = np.concatenate([MESHES["Body"][0][pick(len(MESHES["Body"][0]))[:700]], MESHES["Muzzle"][0][::200]])
GUN_TREE = BVHTree.FromPolygons(MESHES["Body"][0].tolist(), MESHES["Body"][1].tolist())
BOOT = bank["boot"][:: max(1, len(bank["boot"]) // 6000)]


def nearest(where, pts, signed=True) -> float:
    best = 1.0
    for p in pts:
        at, normal, _, d = where.find_nearest(p)
        # Close to a surface the side of its normal tells inside from outside; further off it does not.
        if signed and d < 0.014 and (Vector(p) - at).dot(normal) < 0:
            d = -d
        best = min(best, d)
    return best * 1e3


def measure(name, pose) -> bool:
    rig = solve(pose)
    cape = "cape_shoot" if "shoot" in pose.name else "cape_run_hold" if "run" in pose.name else "cape_hold"
    cuts = {}
    into, brow = rig.torso.inverted(), rig.head.inverted()
    miss = max(rig.miss.values()) * 1e3
    gap, clear = {}, {}
    if rig.gun is not None:
        pts = move(rig.gun, GUN)
        whole = BVHTree.FromPolygons(move(into @ rig.gun, MESHES["Body"][0]).tolist(), MESHES["Body"][1].tolist())
        for part, name_ in (("suit", "suit"), ("pack", "pack"), ("cape", cape)):
            clear[part] = nearest(TREES[name_], move(into, pts), False)
            cuts[part] = len({a for a, _ in whole.overlap(TREES[name_])})
        clear["head"] = nearest(TREES["head"], move(brow, pts[::2]))
    touch = {}
    for side in (1, -1):
        glove = move(rig.arms[side][3], hands.shape(side, pose.curl_l if side > 0 else pose.curl_r, rig.grips.get(side)))
        touch[side] = min(nearest(TREES[k], move(into, glove[::70])) for k in ("suit", "pack"))
        if side in rig.grips:
            gap[side] = nearest(GUN_TREE, move(rig.gun.inverted(), glove[::25]))
    sole = {side: move(rig.legs[side][3], BOOT)[:, 2].min() * 1e3 for side in (1, -1)}
    ok = (miss < 3.0 and max(rig.bend.values()) < 50.0 and min(sole.values()) > -0.5 and min(sole.values()) < 0.5
          and not any(cuts.values()) and clear.get("head", 1.0) > 0.0 and all(v <= 0.5 for v in gap.values()))
    text = " ".join(f"{k} {v:5.1f}" for k, v in clear.items())
    gaps = " ".join(f"{'L' if s > 0 else 'R'} {v:4.1f}" for s, v in gap.items())
    print(f"{'ok ' if ok else 'BAD'} {name:15s} miss {miss:3.1f} | bend L {rig.bend[1]:2.0f} R {rig.bend[-1]:2.0f} | gap {gaps:13s} | "
          f"gun: {text:43s} cuts {' '.join(str(v) for v in cuts.values()):8s} | hands L {touch[1]:5.1f} R {touch[-1]:5.1f} | sole L {sole[1]:4.1f} R {sole[-1]:4.1f} | "
          f"twist {pose.twist:3.0f}", flush=True)
    return ok


def posed(name, pose) -> None:
    """The gun against the sleeves as they really are in this pose."""
    figure.clear_scene()
    rig = solve(pose)
    suit = H._flat(importlib.import_module("parts5.suit").build(H.materials(True, R5 / "out" / "hands"), rig))
    graph, text = bpy.context.evaluated_depsgraph_get(), []
    boots = [BVHTree.FromPolygons(move(rig.legs[s][3], bank["boot"] * [s, 1, 1]).tolist(), bank["boot_t"].tolist()) for s in (1, -1)]
    text.append(f"boots crossing {len(boots[0].overlap(boots[1]))}")
    if rig.gun is not None:
        body = BVHTree.FromPolygons(move(rig.gun, MESHES["Body"][0]).tolist(), MESHES["Body"][1].tolist())
        cloth = suit[0].evaluated_get(graph).to_mesh()
        cloth.calc_loop_triangles()
        v = move(suit[0].matrix_world, np.array([p.co for p in cloth.vertices]))
        skin = BVHTree.FromPolygons(v.tolist(), [list(t.vertices) for t in cloth.loop_triangles])
        hits = {a for a, _ in body.overlap(skin)}
        depth = 0.0
        for a in hits:
            for k in MESHES["Body"][1][a]:
                p = Vector(move(rig.gun, MESHES["Body"][0][k][None])[0])
                at, normal, _, d = skin.find_nearest(p)
                depth = max(depth, d if (p - at).dot(normal) < 0 else 0.0)
        text.append(f"gun in uniform {len(hits)} triangles, {depth * 1e3:.1f} mm")
        for s in rig.grips:
            cv, cf = hands.cuff_mesh(rig, s)
            cuff = BVHTree.FromPolygons(cv.tolist(), cf.tolist())
            # The pistol grip runs into the wrist inside the fist; only the stock and barrel count.
            high = {a for a, _ in body.overlap(cuff) if MESHES["Body"][0][MESHES["Body"][1][a], 2].min() > -0.036}
            text.append(f"in cuff {'L' if s > 0 else 'R'} {len(high)}")
    print(f"    {name}: " + ", ".join(text), flush=True)


if __name__ == "__main__":
    good = [measure(name, pose) for name, pose in poses.POSES.items() if name != "run"]
    good += [measure(f"{mode} {i / 8:.3f}", poses.run_cycle(i / 8, mode)) for mode in ("hold", "shoot") for i in range(8)]
    print(f"{sum(good)} of {len(good)} within limits")
    if "--posed" in sys.argv:
        for name in ("hold", "shoot", "run_hold", "run_shoot"):
            posed(name, poses.POSES[name])
        for mode in ("hold", "shoot"):
            posed(f"{mode} 0.25", poses.run_cycle(0.25, mode))
