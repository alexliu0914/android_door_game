"""Mesh primitives for the procedural infantry model. Pure numpy and scipy: no Blender here, so
the geometry can be built and checked without bpy.

A primitive returns (positions, triangles) wound counter-clockwise seen from outside. MeshBuilder
collects them with a colour and an animation part, then works out smooth normals and the final
vertex list (one vertex per distinct position, normal, colour and part).
"""

from __future__ import annotations

import math

import numpy as np
from scipy.spatial import ConvexHull

Vec = np.ndarray


def vec(x: float, y: float, z: float) -> Vec:
    return np.array([x, y, z], dtype=np.float64)


def _unit(v: Vec) -> Vec:
    return v / np.linalg.norm(v)


def frame(axis: Vec) -> tuple[Vec, Vec]:
    """Two unit vectors u, v with u x v = axis, for rings that turn counter-clockwise about it."""
    axis = _unit(axis)
    ref = vec(0, 1, 0) if abs(axis[1]) < 0.9 else vec(1, 0, 0)
    u = _unit(np.cross(ref, axis))
    return u, np.cross(axis, u)


def ring(center: Vec, axis: Vec, ru: float, rv: float, n: int, turn: float = 0.0) -> Vec:
    u, v = frame(axis)
    t = np.arange(n) * (math.tau / n) + turn
    return center + np.outer(np.cos(t) * ru, u) + np.outer(np.sin(t) * rv, v)


def loft(rings: list[Vec], closed: bool = True, cap_start: bool = False, cap_end: bool = False):
    """Quads between consecutive rings. Rings that turn counter-clockwise about the direction the
    loft advances in give outward faces."""
    n = len(rings[0])
    pos = np.concatenate(rings)
    tris: list[tuple[int, int, int]] = []
    span = n if closed else n - 1
    for i in range(len(rings) - 1):
        a, b = i * n, (i + 1) * n
        for j in range(span):
            k = (j + 1) % n
            tris.append((a + j, a + k, b + k))
            tris.append((a + j, b + k, b + j))
    for cap, base, flip in ((cap_start, 0, True), (cap_end, (len(rings) - 1) * n, False)):
        if not cap:
            continue
        center = len(pos)
        pos = np.vstack([pos, pos[base : base + n].mean(axis=0)])
        for j in range(n):
            k = (j + 1) % n
            tris.append((center, base + k, base + j) if flip else (center, base + j, base + k))
    return pos, np.array(tris, dtype=np.int64)


def tube(points: list[Vec], radii: list[float], segs: int, cap_start=False, cap_end=False):
    """A round limb along a polyline. Each joint's ring lies across the bisector of its two
    segments, so an elbow does not pinch."""
    rings = []
    for i, p in enumerate(points):
        before = points[i] - points[i - 1] if i > 0 else points[1] - points[0]
        after = points[i + 1] - points[i] if i < len(points) - 1 else before
        axis = _unit(_unit(before) + _unit(after))
        rings.append((p, axis))
    # One shared frame keeps the rings from twisting against each other.
    u, v = frame(rings[0][1])
    out = []
    t = np.arange(segs) * (math.tau / segs)
    for (p, axis), r in zip(rings, radii):
        pu = _unit(u - axis * np.dot(u, axis))
        pv = np.cross(axis, pu)
        out.append(p + np.outer(np.cos(t) * r, pu) + np.outer(np.sin(t) * r, pv))
    return loft(out, True, cap_start, cap_end)


def hull(points: Vec):
    """Convex hull, faces outward."""
    h = ConvexHull(points)
    pos = points[h.vertices]
    remap = {old: new for new, old in enumerate(h.vertices)}
    center = pos.mean(axis=0)
    tris = []
    for a, b, c in h.simplices:
        pa, pb, pc = points[a], points[b], points[c]
        if np.dot(np.cross(pb - pa, pc - pa), pa - center) < 0:
            b, c = c, b
        tris.append((remap[a], remap[b], remap[c]))
    return pos, np.array(tris, dtype=np.int64)


def box(center: Vec, size: Vec, bevel: float = 0.0, rot: Vec | None = None):
    """A box, chamfered when bevel > 0, optionally turned by a 3x3 matrix about its centre."""
    half = np.asarray(size) * 0.5
    pts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                corner = half * (sx, sy, sz)
                if bevel <= 0.0:
                    pts.append(corner)
                    continue
                for axis in range(3):
                    p = corner.copy()
                    inset = [bevel, bevel, bevel]
                    inset[axis] = 0.0
                    pts.append(p - np.sign(p) * inset)
    pts = np.array(pts)
    if rot is not None:
        pts = pts @ np.asarray(rot).T
    return hull(pts + center)


def fan(points: Vec, facing: Vec):
    """A flat convex polygon facing `facing`."""
    center = points.mean(axis=0)
    pos = np.vstack([points, center])
    n = len(points)
    tris = []
    for j in range(n):
        k = (j + 1) % n
        tri = (n, j, k)
        normal = np.cross(points[j] - center, points[k] - center)
        tris.append(tri if np.dot(normal, facing) > 0 else (n, k, j))
    return pos, np.array(tris, dtype=np.int64)


def rot_x(angle: float) -> Vec:
    c, s = math.cos(angle), math.sin(angle)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(angle: float) -> Vec:
    c, s = math.cos(angle), math.sin(angle)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_z(angle: float) -> Vec:
    c, s = math.cos(angle), math.sin(angle)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


class MeshBuilder:
    def __init__(self) -> None:
        self._chunks: list[dict] = []

    @staticmethod
    def _per_vertex(value, pos: Vec) -> Vec:
        if callable(value):
            value = value(pos)
        if np.ndim(value) == 0:
            return np.full(len(pos), float(value))
        return np.clip(np.asarray(value, dtype=np.float64), 0.0, 1.0)

    def add(
        self,
        prim,
        color,
        part: int,
        weight=0.0,
        smooth: float = 40.0,
        name: str = "",
        weight2=0.0,
        gloss: float = 0.0,
    ) -> None:
        """color: one RGB, or one per triangle. weight: a number, one per vertex, or a function
        of the positions giving one per vertex (0..1, how far along the part a vertex is).
        weight2: a second such weight (R2: how far below the knee). gloss: 1 on surfaces that
        take a highlight. smooth: faces meeting at less than this many degrees share a normal."""
        pos, tris = prim
        pos = np.asarray(pos, dtype=np.float64)
        col = np.asarray(color, dtype=np.float64)
        if col.ndim == 1:
            col = np.tile(col, (len(tris), 1))
        w = self._per_vertex(weight, pos)
        self._chunks.append(
            {
                "pos": pos,
                "tris": tris,
                "col": col,
                "part": part,
                "weight": np.clip(w, 0.0, 1.0),
                "weight2": self._per_vertex(weight2, pos),
                "gloss": float(gloss),
                "smooth": smooth,
                "name": name,
            }
        )

    def build(self) -> dict:
        keys = ("pos", "nrm", "col", "part", "weight", "weight2", "gloss", "tris", "tri_name")
        out = {k: [] for k in keys}
        lookup: dict[tuple, int] = {}
        dropped = 0
        for chunk in self._chunks:
            dropped += self._emit(chunk, out, lookup)
        names = out.pop("tri_name")
        mesh = {k: np.array(v) for k, v in out.items()}
        mesh["tri_name"] = names
        mesh["dropped_degenerate"] = dropped
        return mesh

    @staticmethod
    def _emit(chunk: dict, out: dict, lookup: dict) -> int:
        pos, tris = chunk["pos"], chunk["tris"]
        # Weld by position so normals smooth across colour seams and duplicated ring vertices.
        keys = np.round(pos, 5)
        _, weld = np.unique(keys, axis=0, return_inverse=True)
        weld = weld.reshape(-1)
        cross = np.cross(pos[tris[:, 1]] - pos[tris[:, 0]], pos[tris[:, 2]] - pos[tris[:, 0]])
        area2 = np.linalg.norm(cross, axis=1)
        keep = (area2 > 1e-10) & (weld[tris[:, 0]] != weld[tris[:, 1]])
        keep &= (weld[tris[:, 1]] != weld[tris[:, 2]]) & (weld[tris[:, 0]] != weld[tris[:, 2]])
        face_n = np.zeros_like(cross)
        face_n[keep] = cross[keep] / area2[keep, None]
        around: dict[int, list[int]] = {}
        for f in np.nonzero(keep)[0]:
            for corner in tris[f]:
                around.setdefault(int(weld[corner]), []).append(int(f))
        limit = math.cos(math.radians(chunk["smooth"]))
        for f in np.nonzero(keep)[0]:
            ids = []
            for corner in tris[f]:
                near = around[int(weld[corner])]
                total = np.zeros(3)
                for g in near:
                    if np.dot(face_n[f], face_n[g]) >= limit:
                        total += cross[g]
                n = _unit(total)
                p = pos[corner]
                c = chunk["col"][f]
                wgt = float(chunk["weight"][corner])
                wgt2 = float(chunk["weight2"][corner])
                key = (
                    tuple(np.round(p, 5)),
                    tuple(np.round(n, 3)),
                    tuple(np.round(c, 4)),
                    chunk["part"],
                    round(wgt, 3),
                    round(wgt2, 3),
                    chunk["gloss"],
                )
                idx = lookup.get(key)
                if idx is None:
                    idx = len(out["pos"])
                    lookup[key] = idx
                    out["pos"].append(p)
                    out["nrm"].append(n)
                    out["col"].append(c)
                    out["part"].append(chunk["part"])
                    out["weight"].append(wgt)
                    out["weight2"].append(wgt2)
                    out["gloss"].append(chunk["gloss"])
                ids.append(idx)
            out["tris"].append(ids)
            out["tri_name"].append(chunk["name"])
        return int((~keep).sum())
