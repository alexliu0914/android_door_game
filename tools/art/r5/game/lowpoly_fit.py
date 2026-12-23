"""The kit of the low-poly soldiers: high-poly surfaces to measure, pieces of mesh, and the fit of one to the other.

A piece starts as rings or patches whose points are measured with rays on the high-poly model. fit() then moves all its
vertices together until the flat triangles, not only their corners, lie on that surface: with so few
triangles a polygon whose corners lie on a round sleeve would be a good part too thin.
"""

from __future__ import annotations

import math
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from . import weights

# What a low-poly part is made from, and what the bake may see for it. Names are prefixes of the high-poly objects.
SOURCES = {
    "helmet": ("R5_Helmet", "R5_Stripe", "R5_Crown"),
    "ear_L": ("R5_Ear_L",),
    "ear_R": ("R5_Ear_R",),
    "face": ("R5_Head", "R5_Eye_", "R5_Lash", "R5_Teeth", "R5_Tongue", "R5_MouthFill", "R5_Brow", "R5_Hair", "R5_Neck",
             "R5_CheekPad", "R5_ChinStrap", "R5_HelmetLining"),
    "collar": ("R5_Collar", "R5_ClaspTab"),
    "cape": ("R5_Cape",),
    "suit": ("R5_Suit", "R5_Belt", "R5_Chest", "R5_Pocket"),
    "sleeve_L": ("R5_Suit",),
    "sleeve_R": ("R5_Suit",),
    "cuff_L": ("R5_TrouserCuff_L",),
    "cuff_R": ("R5_TrouserCuff_R",),
    "boot_L": ("R5_Boot_L", "R5_BootVamp_L", "R5_BootCounter_L", "R5_BootStrap_L", "R5_BootRivets_L"),
    "boot_R": ("R5_Boot_R", "R5_BootVamp_R", "R5_BootCounter_R", "R5_BootStrap_R", "R5_BootRivets_R"),
    "sole_L": ("R5_Sole_L", "R5_Tread0_L", "R5_Tread1_L", "R5_Tread2_L", "R5_Tread3_L", "R5_Tread4_L"),
    "sole_R": ("R5_Sole_R", "R5_Tread0_R", "R5_Tread1_R", "R5_Tread2_R", "R5_Tread3_R", "R5_Tread4_R"),
    "glovecuff_L": ("R5_GloveCuff_L",),
    "glovecuff_R": ("R5_GloveCuff_R",),
    "palm": ("R5_Palm_L",),
    "fist": ("R5_Fist_L",),
    "glove_R": ("R5_Hand_R",),
    "gun": ("R5_Gun",),
    "pack": ("R5_Pack",),
    "button": ("R5_ClaspButton",),
}
PARTS = tuple(SOURCES)  # a face's part_id is the place in this list
OTHERS = {"helmet": ("R5_HelmetLining",)}  # objects that a part's prefixes do not mean


def weight_part(part: str) -> str:
    """The name weights.at uses."""
    name, _, tag = part.partition("_")
    return {"helmet": "head", "ear": "head", "face": "head", "sleeve": "suit", "sole": f"boot_{tag}", "button": "collar"}.get(name, part)


def bake_from(part: str, names: list) -> list:
    """The high-poly objects among names whose surface a low-poly part carries."""
    return [n for n in names if n.startswith(SOURCES[part]) and not n.startswith(OTHERS.get(part, ("-",)))]


class Source:
    """The evaluated high-poly soldier in the bind pose, as arrays, with a ray tree for every low-poly part."""

    def __init__(self, objects: list) -> None:
        self.mesh: dict = {}
        self._trees: dict = {}
        graph = bpy.context.evaluated_depsgraph_get()
        for obj in objects:
            shell = obj.evaluated_get(graph)
            mesh = shell.to_mesh()
            mesh.calc_loop_triangles()
            co, tri = np.empty(len(mesh.vertices) * 3), np.empty(len(mesh.loop_triangles) * 3, int)
            mesh.vertices.foreach_get("co", co)
            mesh.loop_triangles.foreach_get("vertices", tri)
            m = np.array(obj.matrix_world)
            shell.to_mesh_clear()
            self.mesh[obj.name] = (co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3], tri.reshape(-1, 3))

    @classmethod
    def load(cls, path: str | Path) -> "Source":
        out = object.__new__(cls)
        data = np.load(path)
        out.mesh = {k[:-2]: (data[k].astype(float), data[k[:-2] + "|t"]) for k in data.files if k.endswith("|v")}
        out._trees = {}
        return out

    def names(self, part: str) -> list:
        """The high-poly objects of a low-poly part, or those that start with the given prefix."""
        return bake_from(part, list(self.mesh)) if part in SOURCES else [n for n in self.mesh if n.startswith(part)]

    def points(self, part: str) -> np.ndarray:
        return np.concatenate([self.mesh[n][0] for n in self.names(part)])

    def tree(self, *parts: str) -> BVHTree:
        if parts not in self._trees:
            names = sorted({n for part in parts for n in self.names(part)})
            co, tri, start = [], [], 0
            for name in names:
                co.append(self.mesh[name][0])
                tri.append(self.mesh[name][1] + start)
                start += len(co[-1])
            self._trees[parts] = BVHTree.FromPolygons(np.concatenate(co).tolist(), np.concatenate(tri).tolist(), all_triangles=True)
        return self._trees[parts]


def unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def shoot(tree: BVHTree, start, way, reach: float = 1.0):
    """The first spot of the surface that a ray meets, or None."""
    spot = tree.ray_cast(Vector(start), Vector(way), reach)[0]
    return None if spot is None else np.array(spot)


def inward(tree: BVHTree, centre, way, far: float) -> np.ndarray:
    """The outermost surface point seen from centre in direction way, looking back from far."""
    way = unit(way)
    spot = shoot(tree, np.asarray(centre) + way * far, -way, far)
    return np.asarray(centre) + way * far * 0.5 if spot is None else spot


def ring(tree: BVHTree, centre, u, v, angles, far: float) -> np.ndarray:
    """A closed ring round centre: u at 0 degrees, v at 90."""
    return np.array([inward(tree, centre, math.cos(a) * np.asarray(u, float) + math.sin(a) * np.asarray(v, float), far)
                     for a in np.radians(angles)])


class Piece:
    """One part of the soldier: vertices, polygons that turn left seen from outside, and edges cut in the UV map."""

    def __init__(self, part: str, density: float = 1.0) -> None:
        self.part, self.density = part, density
        self.co: list = []
        self.faces: list = []
        self.seams: set = set()
        self.hard: set = set()  # edges that stay sharp whatever their angle; always seams as well
        self.hung: dict = {}  # part -> vertices that move with that part instead of their own

    def add(self, points) -> list:
        first = len(self.co)
        self.co += [np.asarray(p, float) for p in points]
        return list(range(first, len(self.co)))

    def face(self, *ids) -> None:
        ids = [a for a, b in zip(ids, (*ids[1:], ids[0])) if a != b]
        if len(ids) > 2:
            self.faces.append(tuple(ids))

    def band(self, a: list, b: list, closed: bool = True, skip=()) -> None:
        """Quads between two rows of equal length. Seen from outside, a runs to the right and b lies above it."""
        n = len(a)
        for i in range(n if closed else n - 1):
            if i not in skip:
                k = (i + 1) % n
                self.face(a[i], a[k], b[k], b[i])

    def rows(self, rings: list, closed: bool = True) -> list:
        ids = [self.add(r) for r in rings]
        for a, b in zip(ids, ids[1:]):
            self.band(a, b, closed)
        return ids

    def cap(self, row: list, seam: bool = True) -> None:
        """Closes a ring that turns left seen from outside."""
        self.face(*row)
        if seam:
            self.cut(row, True)

    def cut(self, path: list, closed: bool = False, hard: bool = False) -> None:
        for a, b in zip(path, path[1:] + path[:1] if closed else path[1:]):
            self.seams.add((min(a, b), max(a, b)))
            if hard:
                self.hard.add((min(a, b), max(a, b)))

    def triangles(self) -> np.ndarray:
        """A quad is cut along its shorter diagonal, a larger polygon in a zigzag, which avoids slivers."""
        out = []
        for f in self.faces:
            if len(f) == 4:
                a, b, c, d = (self.co[i] for i in f)
                f = f if np.linalg.norm(a - c) <= np.linalg.norm(b - d) else (*f[1:], f[0])
                out += [(f[0], f[1], f[2]), (f[0], f[2], f[3])]
                continue
            lo, hi, low = 0, len(f) - 1, True
            while hi - lo > 1:
                out.append((f[lo], f[lo + 1], f[hi]) if low else (f[lo], f[hi - 1], f[hi]))
                lo, hi, low = (lo + 1, hi, False) if low else (lo, hi - 1, True)
        return np.array(out)

    def mirrored(self, part: str) -> "Piece":
        out = Piece(part, self.density)
        out.co = [p * [-1.0, 1.0, 1.0] for p in self.co]
        out.faces = [f[::-1] for f in self.faces]
        out.seams, out.hard = set(self.seams), set(self.hard)
        out.hung = {name.replace("_L", "_R"): ids for name, ids in self.hung.items()}
        return out


def sparse(lines: np.ndarray, count: int) -> list:
    """The count + 1 columns of a bundle of curves (columns x curves x 3), first and last included, whose straight joints
    stay closest to all the curves at once. An evenly spaced choice cuts corners twice as far."""
    n = len(lines)
    miss = np.zeros((n, n))
    for i in range(n):
        for j in range(i + 2, n):
            along, off = lines[j] - lines[i], lines[i:j + 1] - lines[i]
            t = np.clip((off * along).sum(-1) / np.maximum((along * along).sum(-1), 1e-12), 0.0, 1.0)
            miss[i, j] = np.linalg.norm(off - t[..., None] * along, axis=-1).max()
    worst, back = np.where(np.arange(n) == 0, 0.0, np.inf), []
    for _ in range(count):
        cost = np.where(np.arange(n)[:, None] < np.arange(n)[None], np.maximum(worst[:, None], miss), np.inf)
        back.append(cost.argmin(0))
        worst = cost.min(0)
    out = [n - 1]
    for step in back[::-1]:
        out.append(int(step[out[-1]]))
    return out[::-1]


def bound(piece: Piece) -> tuple[np.ndarray, np.ndarray]:
    """Bones and weights of a piece's vertices."""
    co = np.array(piece.co)
    bones, share = weights.at(weight_part(piece.part), co)
    for other, ids in piece.hung.items():
        bones[ids], share[ids] = weights.at(weight_part(other), co[ids])
    return bones, share


SPOTS = np.array([(1, 0, 0), (0, 1, 0), (0, 0, 1), (4, 1, 1), (1, 4, 1), (1, 1, 4), (1, 1, 1),
                  (3, 3, 0.5), (3, 0.5, 3), (0.5, 3, 3)], float)
SPOTS /= SPOTS.sum(1, keepdims=True)


def fit(piece: Piece, tree: BVHTree, reach: float = 0.02, stay: float = 0.15, rounds: int = 5, hold=(), flat=()) -> None:
    """Moves the vertices until spots spread over all triangles lie on the surface, measured along the triangles'
    normals. stay pulls each vertex back to where it was built; hold are fixed, flat move but not along X (middle line)."""
    tri, base = piece.triangles(), np.array(piece.co)
    co, n = base.copy(), len(base)
    pull = np.full((n, 3), stay)
    pull[list(hold)] = 1e4
    pull[list(flat), 0] = 1e4
    for _ in range(rounds):
        corner = co[tri]
        normal = np.cross(corner[:, 1] - corner[:, 0], corner[:, 2] - corner[:, 0])
        area = np.linalg.norm(normal, axis=1)
        normal = unit(normal)
        a, b = np.zeros((3 * n, 3 * n)), (pull * base).ravel()
        a[np.arange(3 * n), np.arange(3 * n)] = pull.ravel()
        weight = area / max(area.mean(), 1e-12) / len(SPOTS) * 3.0
        for t, ids in enumerate(tri):
            for share in SPOTS:
                p = share @ corner[t]
                hit = tree.ray_cast(Vector(p + normal[t] * reach), Vector(-normal[t]), 2.0 * reach)
                if hit[0] is None or hit[1].dot(Vector(normal[t])) < 0.25:
                    continue
                row = (share[:, None] * normal[t]).ravel()
                index = (ids[:, None] * 3 + np.arange(3)).ravel()
                a[np.ix_(index, index)] += weight[t] * np.outer(row, row)
                b[index] += weight[t] * row * (normal[t] @ np.array(hit[0]))
        co = np.linalg.solve(a, b).reshape(-1, 3)
    piece.co = list(co)
