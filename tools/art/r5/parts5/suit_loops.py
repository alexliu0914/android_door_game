"""Belt loops: thick closed strips that lie on the belt the pack module really makes, and are tacked to the trousers."""

from __future__ import annotations

from collections import defaultdict

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from bust import geo
from bust.body import torso_at_x

HALF, THICK = 0.0090, 0.0027
GAP = 0.0003  # air between the strip and what it lies on: too little to see
WAIST = 0.350
FOOT = 0.3195  # height of the lower end
FAR = 0.05


def _belt_tree(cloth) -> BVHTree:
    """The belt, made once more in rest coordinates, looked at and thrown away: the suit is built before the pack."""
    from . import pack

    made = pack.build_belt(defaultdict(lambda: cloth), Matrix())
    belt = next(o for o in made if o.name.split(".")[0] == "R5_Belt")
    graph = bpy.context.evaluated_depsgraph_get()
    graph.update()
    shell = belt.evaluated_get(graph)
    mesh = shell.to_mesh()
    tree = BVHTree.FromPolygons([v.co.copy() for v in mesh.vertices], [tuple(p.vertices) for p in mesh.polygons])
    shell.to_mesh_clear()
    for obj in made:
        data = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(data)
    return tree


class _Probe:
    """Heights over the torso's plain shape, seen from straight outside at one loop."""

    def __init__(self, x: float, trees: tuple) -> None:
        self.x, self.trees = x, trees
        self.normal = torso_at_x(x * 0.8, WAIST)[1]
        self.across = Vector((0, 0, 1)).cross(self.normal).normalized()

    def spot(self, u: float, z: float, h: float) -> Vector:
        p = torso_at_x(self.x, z)[0] + self.across * (HALF * u) + self.normal * h
        return Vector((p.x, p.y, z))

    def height(self, which: int, u: float, z: float) -> float:
        where, _, _, d = self.trees[which].ray_cast(self.spot(u, z, FAR), -self.normal, 2 * FAR)
        return FAR - d if where is not None else -FAR


def _path(probe: _Probe, u: float, edge: float) -> np.ndarray:
    """(z, height) of the strip's inner face at one place across it, from under the chest strap's tab to the foot."""
    on_belt = max(probe.height(0, u, z) for z in (0.340, 0.345, 0.350)) + GAP
    # A thigh lifted against the belt swallows the foot; the loop never climbs out over it.
    foot = [min(probe.height(1, u, z) + GAP, on_belt - 0.0025) for z in (0.3270, 0.3235, FOOT)]
    drop = on_belt - foot[0]
    return np.array([
        (0.3640, on_belt - 0.0062), (0.3600, on_belt - 0.0040), (0.3565, on_belt - 0.0014), (0.3535, on_belt - 0.0002), (0.3490, on_belt),
        (0.3440, on_belt), (0.3390, on_belt), (edge + 0.0022, on_belt), (edge + 0.0004, on_belt - 0.0004),
        (edge - 0.0004, on_belt - 0.0016), (edge - 0.0013, on_belt - 0.45 * drop), (edge - 0.0024, foot[0] + 0.0014),
        (edge - 0.0040, foot[0] + 0.0003), (0.3270, foot[0]), (0.3235, foot[1]), (FOOT + 0.0008, foot[2] * 0.8 + foot[1] * 0.2), (FOOT, foot[2])])


def build(tailor) -> list:
    trees = (_belt_tree(tailor.cloth), tailor.bind.posed.tree(), tailor.bind.bvh)
    bm = bmesh.new()
    inner = [(u, 0.0) for u in (-0.90, -0.45, 0.0, 0.45, 0.90)]
    section = inner + [(1.0, 0.18), (1.0, 0.70)] + [(-u, 1.0 + 0.10 * (1 - u * u)) for u, _ in inner] + [(-1.0, 0.70), (-1.0, 0.18)]
    for x in (0.0705, -0.0705):
        probe = _Probe(x, trees)
        # The belt's lower edge is where it stops standing clear of the trousers.
        edge = min(z for z in np.arange(0.3290, 0.3450, 0.0004) if probe.height(0, 0.0, z) > probe.height(2, 0.0, z) + 0.002)
        rows = []
        columns = {}
        for u, _ in section:
            if u not in columns:
                p = _path(probe, u, edge)
                t = np.gradient(p, axis=0)
                n = np.column_stack([-t[:, 1], t[:, 0]])
                n *= np.sign(n[:, 1:2] + 1e-9)
                n /= np.linalg.norm(n, axis=1)[:, None]
                steep = np.abs(t[:, 0]) < 1e-6
                n[steep] = (-1.0, 0.0)
                columns[u] = (p, n)
        count = len(columns[0.0][0])
        for j in range(count):
            row = []
            for u, k in section:
                p, n = columns[u]
                z, h = p[j] + n[j] * THICK * k
                row.append(probe.spot(u, z, h))
            rows.append(row)
        ends = [sum(rows[j], Vector()) / len(section) for j in (0, -1)]
        geo.loft(bm, rows, start=ends[0], end=ends[1])
        # Two short rows of thread hold the foot down.
        tack = probe.height(0, 0.0, 0.345) - 0.0025
        for z in (0.3262, 0.3224):
            line = [probe.spot(u, z, min(probe.height(1, u, z) + GAP, tack) + THICK * (1.0 + 0.1 * (1 - u * u))) for u in np.linspace(-0.62, 0.62, 9)]
            geo.dashes(tailor.sewn, line, [probe.normal] * 9, dash=0.0028, gap=0.0010, width=0.00055, lift=0.0, count=3)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return [geo.make_object("R5_BeltLoops", bm, tailor.cloth, tailor.matrix, subsurf=2)]
