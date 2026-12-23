"""Measures the two low-poly soldiers against the high-poly one and against the rules of the game's renderer.

  python game/lowpoly_check.py --models <folder with lite.blend, standard.blend> [--source cache.npz] [--json out.json] [--fast]

Everything is read back from the saved objects. Limits, printed as problems when missed: triangles 700-1300 and 1500-2600;
at most two weights, sum 1; no UV overlap; no degenerate triangle; outline overlap (IoU) at least 0.93 for Standard and 0.90 for
Lite; no spot where a back face shows larger than 0.25 % of the figure, and no more than 0.30 % where the ground shines
through; the gun no deeper than 3 mm in the thigh.
"""

from __future__ import annotations

import argparse
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from bust.rig import solve  # noqa: E402
from game import clips, lowpoly_view, weights  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game.lowpoly_finish import islands  # noqa: E402
from game.lowpoly_fit import PARTS, Source  # noqa: E402
from parts5 import poses  # noqa: E402

TRIANGLES = {"lite": (700, 1300), "standard": (1500, 2600)}
OVERLAP = {"lite": 0.90, "standard": 0.93}
VIEWS = tuple(lowpoly_view.VIEWS)
# Why a part may be open: (part, reason). An open edge anywhere else is a mistake.
OPEN = {
    "helmet": "ends under the ear cups and at the skin", "ear": "stands on the helmet", "face": "ends under the helmet and in the collar",
    "collar": "ends under the cape and in the neck", "cape": "the lower face ends out of sight under the shoulders",
    "suit": "neck in the collar, trouser ends in the cuffs",
    "sleeve": "ends in the trunk and in the glove cuff", "sole": "ends in the boot",
    "boot": "ends in the sole and in the trouser cuff", "palm": "ends in the cuff",
    "fist": "ends in the cuff", "glove": "ends in the cuff", "gun": "sights and grip stand on the body, the muzzle on its front",
    "button": "stands on the collar", "pack": "flat against the back; pouches, straps and buckles stand on it",
}


class Model:
    """What the exporter will see, as arrays."""

    def __init__(self, blend: str | Path) -> None:
        with bpy.data.libraries.load(str(blend)) as (inside, wanted):
            wanted.objects = [n for n in inside.objects if n.startswith("infantry_r5_")]
        obj = wanted.objects[0]
        mesh = obj.data
        self.name, self.slots, self.layers = obj.name, len(obj.material_slots), len(mesh.uv_layers)
        n, loops = len(mesh.vertices), len(mesh.loops)
        self.sizes = {p.loop_total for p in mesh.polygons}

        def read(items, key: str, width: int, count: int, kind=float) -> np.ndarray:
            out = np.empty(count * width, kind)
            items.foreach_get(key, out)
            return out.reshape(count, width)

        self.co = read(mesh.vertices, "co", 3, n)
        self.tri = read(mesh.loops, "vertex_index", 1, loops, np.int32).reshape(-1, 3)
        self.uv = read(mesh.uv_layers[0].data, "uv", 2, loops).reshape(-1, 3, 2)
        self.normal = read(mesh.corner_normals, "vector", 3, loops).reshape(-1, 3, 3)
        self.part = read(mesh.attributes["part_id"].data, "value", 1, len(self.tri), np.int32)[:, 0]
        self.bones, self.weight, self.groups = np.zeros((n, 2), int), np.zeros((n, 2)), np.zeros(n, int)
        names = [g.name for g in obj.vertex_groups]
        for v in mesh.vertices:
            held = sorted(((g.weight, sk.INDEX[names[g.group]]) for g in v.groups if g.weight > 0.0), reverse=True)
            self.groups[v.index] = len(held)
            for k, (w, b) in enumerate(held[:2]):
                self.bones[v.index, k], self.weight[v.index, k] = b, w

    def of(self, *names: str) -> np.ndarray:
        """Triangles of the parts that start with one of the names."""
        return self.tri[np.isin(self.part, [i for i, p in enumerate(PARTS) if p.startswith(names)])]

    def posed(self, posed: dict) -> np.ndarray:
        return weights.skin(self.co, self.bones, self.weight, posed)

    def shape(self) -> lowpoly_view.Shape:
        return lowpoly_view.Shape(self.co, self.tri, self.bones, self.weight, self.normal, self.part)


# --- the mesh itself ---------------------------------------------------------------------------
def edges_of(tri: np.ndarray) -> dict:
    beside = defaultdict(list)
    for t, ids in enumerate(tri.tolist()):
        for k in range(3):
            a, b = ids[k], ids[(k + 1) % 3]
            beside[min(a, b), max(a, b)].append(t)
    return beside


def mesh_report(m: Model) -> dict:
    p = m.co[m.tri]
    side = np.linalg.norm(p - np.roll(p, -1, 1), axis=2)
    area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    height = 2.0 * area / side.max(1)
    beside = edges_of(m.tri)
    open_edges = Counter(PARTS[m.part[t[0]]] for t in beside.values() if len(t) == 1)
    total = m.weight.sum(1)
    left = [sk.INDEX["palm_L"], sk.INDEX["fist_L"]]
    held = (np.isin(m.bones, left) & (m.weight > 0.0)).any(1)
    others = np.unique(m.of(*(q for q in PARTS if q not in ("palm", "fist"))))
    corners = np.c_[m.tri.ravel(), np.round(m.uv.reshape(-1, 2), 5), np.round(m.normal.reshape(-1, 3), 3)]
    return {
        "triangles": len(m.tri), "vertices": len(m.co), "polygon_sizes": sorted(m.sizes), "materials": m.slots, "uv_layers": m.layers,
        "gpu_vertices": len(np.unique(corners, axis=0)),
        "per_part": {PARTS[i]: int(n) for i, n in sorted(Counter(m.part.tolist()).items())},
        "height_m": round(float(np.ptp(m.co[np.unique(m.of("helmet", "sole")), 2])), 4),
        "bones_used": len(np.unique(m.bones[m.weight > 0])),
        "max_weights": int(m.groups.max()), "weight_sum_error": float(np.abs(total - 1.0).max()),
        "other_parts_on_hidden_hands": int(held[others].sum()),
        "degenerate": int(((area < 1e-8) | (height < 1e-4)).sum()), "thinnest_height_mm": round(float(height.min()) * 1000, 3),
        "edges_with_3_faces": sum(len(t) > 2 for t in beside.values()),
        "open_edges": {part: [n, OPEN[part.partition("_")[0]]] for part, n in sorted(open_edges.items())},
    }


def uv_report(m: Model, size: int = 1024) -> dict:
    """Overlaps are counted on a texel grid: how often a texel's middle lies in more than one triangle."""
    hits, owner = np.zeros((size, size), int), np.full((size, size), -1)
    uv = m.uv * size
    double = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    area = double[0][:, 0] * double[1][:, 1] - double[0][:, 1] * double[1][:, 0]
    island = islands(m.tri, m.uv)
    for t in range(len(uv)):
        lo, hi = np.floor(uv[t].min(0)).astype(int).clip(0, size), np.ceil(uv[t].max(0)).astype(int).clip(0, size)
        x, y = np.meshgrid(np.arange(lo[0], hi[0]) + 0.5, np.arange(lo[1], hi[1]) + 0.5)
        if x.size == 0 or abs(area[t]) < 1e-9:
            continue
        a, b, c = uv[t]
        w1 = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / area[t]
        w2 = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / area[t]
        inside = (w1 > 1e-6) & (w2 > 1e-6) & (w1 + w2 < 1 - 1e-6)
        ys, xs = (y[inside] - 0.5).astype(int), (x[inside] - 0.5).astype(int)
        hits[ys, xs] += 1
        owner[ys, xs] = island[t]
    p = m.co[m.tri]
    real = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    density = {}
    for part in np.unique(m.part):
        pick = m.part == part
        density[PARTS[part]] = round(float(np.sqrt(0.5 * np.abs(area[pick]).sum() / real[pick].sum())))
    return {"overlap_texels": int((hits > 1).sum()), "coverage": round(float((hits > 0).mean()), 3), "islands": int(island.max() + 1),
            "mirrored_triangles": int((area < 0).sum()), "outside": int(((m.uv < 0) | (m.uv > 1)).any((1, 2)).sum()),
            "closest_islands_px": _closest(owner), "texels_per_metre_at_1024": density}


def _closest(owner: np.ndarray) -> int:
    """The smallest distance in texels between two islands, up to 8."""
    grown = owner.copy()
    for step in range(1, 9):
        for axis, way in ((0, 1), (0, -1), (1, 1), (1, -1)):
            near = np.roll(grown, way, axis)
            if ((grown >= 0) & (near >= 0) & (grown != near)).any():
                return 2 * step - 2
            grown = np.where(grown < 0, near, grown)
    return 16


# --- against the high-poly model ---------------------------------------------------------------
def outlines(m: Model, cloud: lowpoly_view.Cloud, shots: dict, size: int = 512) -> dict:
    """IoU of the filled outlines. shots: name -> deltas or None."""
    from scipy import ndimage

    out = {}
    for name, posed in shots.items():
        low, high, row = m.posed(posed) if posed else m.co, cloud.posed(posed), {}
        for view in VIEWS:
            a = lowpoly_view.raster(low, m.tri, view, size, 1.15, False)[0] >= 0
            b = ndimage.binary_closing(np.pad(lowpoly_view.splat(high, view, size, 1.15, 0)[0] >= 0, 4), iterations=3)[4:-4, 4:-4]
            row[view] = round(float((a & b).sum() / (a | b).sum()), 4)
        out[name] = row
    return out


def back_faces(m: Model, name: str, frames: list, size: int = 260) -> dict:
    """Where the nearest surface shows its back, the game's shader shows what lies behind it. Worst share of the figure's
    pixels. Single rows of pixels along an outline are the raster's own error, so only spots at least two pixels wide
    count. see_through is the worst share where nothing lies behind, single pixels included: there the ground shines through."""
    from scipy import ndimage

    worst, where, total, through = 0.0, "", [], 0.0
    for k in frames:
        co = m.posed(clips.deltas(name)[k])
        p = co[m.tri]
        normal = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        for view in VIEWS:
            best = lowpoly_view.raster(co, m.tri, view, size, 1.3, False)[0]
            seen = best[best >= 0]
            behind = (best >= 0) & (normal[best] @ lowpoly_view.axes(view)[2] < 0.0)
            if behind.any():
                nothing = lowpoly_view.raster(co, m.tri, view, size, 1.3, True)[0] < 0
                through = max(through, float((behind & nothing).sum()) / len(seen))
            back = best[ndimage.binary_opening(behind, np.ones((2, 2)))]
            share = len(back) / len(seen)
            total.append(share)
            if share > worst:
                parts = Counter(PARTS[i] for i in m.part[back]).most_common(2)
                worst, where = share, f"key {k} {view}: {', '.join(f'{p} {n} px' for p, n in parts)}"
    return {"worst_percent": round(100 * worst, 3), "mean_percent": round(100 * float(np.mean(total)), 4), "where": where,
            "see_through_percent": round(100 * through, 3)}


# --- crossings and volumes -----------------------------------------------------------------------
def gun_in_leg(m: Model, name: str) -> dict:
    """The gun against the trousers: crossing triangles, and how deep a spot of the gun lies under the cloth."""
    gun, cloth = m.of("gun"), m.of("suit")
    low = cloth[(m.co[cloth][:, :, 2] < 0.330).all(1)]
    share = np.random.default_rng(3).dirichlet([1, 1, 1], 24)
    rows = {}
    for k, posed in enumerate(clips.deltas(name)[: clips.CLIPS[name].frames]):
        co = m.posed(posed)
        tree = BVHTree.FromPolygons(co.tolist(), low.tolist(), all_triangles=True)
        hits = len(tree.overlap(BVHTree.FromPolygons(co.tolist(), gun.tolist(), all_triangles=True)))
        deep = 0.0
        for spot in np.einsum("sk,tkj->tsj", share, co[gun]).reshape(-1, 3) if hits else ():
            near, normal, _, far = tree.find_nearest(Vector(spot), 0.03)
            if near is not None and (Vector(spot) - near).dot(normal) < -0.7 * far:
                deep = max(deep, far)
        if hits:
            rows[k] = [hits, round(deep * 1000, 1)]
    return {"frames_with_crossing": rows, "deepest_mm": max((d for _, d in rows.values()), default=0.0)}


def volume(co: np.ndarray, tri: np.ndarray) -> float:
    """Of a tube whose open ends are closed with a fan."""
    p = co[tri]
    total = np.einsum("ij,ij->i", p[:, 0], np.cross(p[:, 1], p[:, 2])).sum()
    ends = {}
    for (a, b), t in edges_of(tri).items():
        if len(t) == 1:
            ids = tri[t[0]].tolist()
            a, b = (a, b) if (ids.index(b) - ids.index(a)) % 3 == 1 else (b, a)
            ends[b] = a
    while ends:
        first = next(iter(ends))
        loop, at = [first], ends.pop(first)
        while at != first:
            loop.append(at)
            at = ends.pop(at)
        q, middle = co[loop], co[loop].mean(0)
        total += np.einsum("ij,ij->i", np.broadcast_to(middle, q.shape), np.cross(q, np.roll(q, -1, 0))).sum()
    return total / 6.0


def tube(rows: np.ndarray, way: int) -> np.ndarray:
    """Triangles between the vertex rings of the high-poly cage."""
    a, b, c, d = rows[:-1], np.roll(rows[:-1], -1, 1), np.roll(rows[1:], -1, 1), rows[1:]
    out = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
    return out if way > 0 else out[:, ::-1]


def joints(m: Model) -> dict:
    """The smallest volume of a sleeve and of a trouser leg over all clips, against the rest pose."""
    out, cage = {}, weights.uniform().cage
    for side, tag in sk.SIDES:
        leg = m.of("suit")
        leg = leg[((m.co[leg][:, :, 0] * side > -1e-3).all(1)) & (m.co[leg][:, :, 2] < 0.305).all(1) & (m.co[leg][:, :, 2].min(1) < 0.262)]
        for name, tri in ((f"sleeve_{tag}", m.of(f"sleeve_{tag}")), (f"leg_{tag}", leg)):
            rest = volume(m.co, tri)
            worst = min((volume(m.posed(d), tri) / rest, clip, k) for clip in clips.CLIPS for k, d in enumerate(clips.deltas(clip)))
            high = tube(np.array((cage.arm if "sleeve" in name else cage.leg)[side]), side if "leg" in name else -side)
            bones, share = weights.at("suit", cage.co)
            posed = weights.skin(cage.co, bones, share, clips.deltas(worst[1])[worst[2]])
            out[name] = {"least_volume": round(float(worst[0]), 3), "where": f"{worst[1]} key {worst[2]}",
                         "high_poly_there": round(float(volume(posed, high) / volume(cage.co, high)), 3)}
    return out


# --- report ------------------------------------------------------------------------------------
def problems(lod: str, row: dict) -> list:
    mesh, uv, out = row["mesh"], row["uv"], []
    lo, hi = TRIANGLES[lod]
    tests = {
        "triangle count": lo <= mesh["triangles"] <= hi, "weights": mesh["max_weights"] <= 2 and mesh["weight_sum_error"] < 1e-4,
        "cuff on a hidden hand": mesh["other_parts_on_hidden_hands"] == 0, "degenerate triangles": mesh["degenerate"] == 0,
        "edge with three faces": mesh["edges_with_3_faces"] == 0, "uv overlap": uv["overlap_texels"] == 0,
        "uv flipped or outside": uv["mirrored_triangles"] + uv["outside"] == 0,
        "one material, one uv layer": (mesh["materials"], mesh["uv_layers"]) == (1, 1),
        "outline": min(v for r in row["outline"].values() for v in r.values()) >= OVERLAP[lod],
        "back faces show": max(r["worst_percent"] for r in row["back_faces"].values()) <= 0.25,
        "see-through gap": max(r["see_through_percent"] for r in row["back_faces"].values()) <= 0.30,
        "gun in the thigh": max(r["deepest_mm"] for r in row["gun_in_leg"].values()) <= 3.0,
    }
    out += [name for name, fine in tests.items() if not fine]
    return out


def check(lod: str, blend: Path, cloud: lowpoly_view.Cloud, fast: bool) -> dict:
    m = Model(blend)
    shots = {"bind": None, **{n: sk.deltas(sk.from_rig(solve(poses.POSES[n]), True)) for n in ("hold", "run_shoot")}}
    row = {"mesh": mesh_report(m), "uv": uv_report(m), "outline": outlines(m, cloud, shots), "back_faces": {}, "gun_in_leg": {}}
    for name, clip in clips.CLIPS.items():
        step = max(1, clip.frames // (2 if fast else 6))
        row["back_faces"][name] = back_faces(m, name, list(range(0, clip.frames + 1, step)))
        row["gun_in_leg"][name] = gun_in_leg(m, name)
    row["joints"] = joints(m)
    row["problems"] = problems(lod, row)
    return row


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", required=True)
    ap.add_argument("--source", default="")
    ap.add_argument("--json", default="")
    ap.add_argument("--fast", action="store_true", help="only a few keys of every clip for the back faces")
    a = ap.parse_args()
    from game import lowpoly

    cloud = lowpoly_view.Cloud(Source.load(a.source) if a.source else lowpoly.high_poly())
    result = {lod: check(lod, Path(a.models).resolve() / f"{lod}.blend", cloud, a.fast) for lod in lowpoly.LODS}
    for lod, row in result.items():
        for topic, value in row.items():
            print(lod, topic, json.dumps(value))
    if a.json:
        Path(a.json).write_text(json.dumps(result, indent=1))


if __name__ == "__main__":
    main()
