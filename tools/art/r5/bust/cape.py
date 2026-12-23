"""The R4B shoulder cape, draped by projection.

Each of the cape's radial lines is laid out from the neck like a strip of thick cloth: it runs
outwards, may bend only so much per step, and at every step is held up by whatever is under it
(shoulders, upper arms, the pack), found with a ray cast straight down. Where nothing holds it,
it bends over and hangs. A few soft folds are then pressed into the parts that hang free.

Blender's cloth solver was tried first (cape_cloth_trial.py): at this size it either ruffled
like a circle skirt or bunched up round the neck, so it is kept only as a record.
"""

from __future__ import annotations

import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from . import geo

NECK_R = 0.058
NECK_Z = 0.552
LON = 144
ROWS = 30
# Cloth length from the neck by angle from the front, degrees. The back comes to a point.
LENGTH = [(0.0, 0.058), (9.0, 0.086), (22.0, 0.134), (38.0, 0.166), (62.0, 0.184), (90.0, 0.190),
          (125.0, 0.180), (148.0, 0.198), (165.0, 0.228), (180.0, 0.258)]
OPEN_DEG = (5.0, 15.0)  # half opening at the neck and at the hem
CLEAR = 0.0045  # the cloth's underside rides this far above what carries it
ROLL = 0.030  # radius of the roll where the cloth leaves what carries it: thick cloth
HANG = math.radians(77.0)  # steepest fall; short of vertical, so the hem stands off a little
THICK = 0.0068


def _support(objects, matrix_inv: Matrix) -> BVHTree:
    verts, polys = [], []
    graph = bpy.context.evaluated_depsgraph_get()
    for obj in objects:
        mesh = obj.evaluated_get(graph).to_mesh()
        m = matrix_inv @ obj.matrix_world
        base = len(verts)
        verts.extend(m @ v.co for v in mesh.vertices)
        polys.extend(tuple(base + i for i in p.vertices) for p in mesh.polygons)
        obj.evaluated_get(graph).to_mesh_clear()
    return BVHTree.FromPolygons(verts, polys)


def _height(tree: BVHTree, x: float, y: float) -> float:
    hit = tree.ray_cast(Vector((x, y, 0.9)), Vector((0.0, 0.0, -1.0)))
    return hit[0].z if hit[0] is not None else -1.0


def _fall(d: float) -> float:
    """How far thick cloth has dropped a distance d past the thing that carries it: a roll of
    radius ROLL, then a straight fall at the HANG angle."""
    d0 = ROLL * math.sin(HANG)
    if d < d0:
        return ROLL - math.sqrt(ROLL * ROLL - d * d)
    return ROLL * (1.0 - math.cos(HANG)) + (d - d0) * math.tan(HANG)


def _strip(tree: BVHTree, u: float) -> tuple[list[Vector], list[float]]:
    """One radial line of cloth. Returns its points and how free each hangs (0 carried, 1 free)."""
    nominal = abs((360.0 * u + 180.0) % 360.0 - 180.0)
    length = geo.lerp_table(LENGTH, nominal)[0]
    samples = 72

    def angle(tau: float) -> float:
        gap = math.radians(OPEN_DEG[0] + (OPEN_DEG[1] - OPEN_DEG[0]) * tau ** 0.8)
        return gap + (math.tau - 2.0 * gap) * u

    rhos = [NECK_R + length * k / (samples - 1) for k in range(samples)]
    xy = []
    for k, rho in enumerate(rhos):
        a = angle(k / (samples - 1))
        xy.append((math.sin(a) * rho, -math.cos(a) * rho * 0.97))
    floor = [_height(tree, x, y) + CLEAR for x, y in xy]
    floor[0] = max(floor[0], NECK_Z)
    # The cloth is the upper envelope of everything that carries it, each support shedding the
    # cloth along the same roll-then-fall curve.
    line = [max(floor[m] - _fall(abs(rho - rhos[m])) for m in range(samples)) for rho in rhos]
    # Walk the line by cloth length.
    points, free = [], []
    ds = length / ROWS
    k, done = 0, 0.0
    seg = math.hypot(rhos[1] - rhos[0], line[1] - line[0])
    for j in range(ROWS + 1):
        want = j * ds
        while k < samples - 2 and done + seg < want:
            done += seg
            k += 1
            seg = math.hypot(rhos[k + 1] - rhos[k], line[k + 1] - line[k])
        f = min(max((want - done) / seg, 0.0), 1.0) if seg > 1e-9 else 0.0
        x = xy[k][0] + (xy[k + 1][0] - xy[k][0]) * f
        y = xy[k][1] + (xy[k + 1][1] - xy[k][1]) * f
        z = line[k] + (line[k + 1] - line[k]) * f
        under = floor[k] + (floor[k + 1] - floor[k]) * f
        points.append(Vector((x, y, z)))
        free.append(min(max((z - under) / 0.014, 0.0), 1.0))
    return points, free


def drape(colliders, matrix: Matrix) -> list[list[Vector]]:
    tree = _support(colliders, matrix.inverted())
    strips = [_strip(tree, i / LON) for i in range(LON + 1)]
    cols = [s[0] for s in strips]
    free = [s[1] for s in strips]
    # Even out the step-to-step noise of the ray casts across neighbouring strips.
    for _ in range(3):
        new = [[p.copy() for p in col] for col in cols]
        for i in range(1, LON):
            for j in range(1, ROWS + 1):
                new[i][j] = cols[i][j].lerp((cols[i - 1][j] + cols[i + 1][j]) * 0.5, 0.6)
        cols = new
    for i in range(LON + 1):
        u = i / LON
        a = math.tau * u
        for j in range(ROWS + 1):
            t = j / ROWS
            p = cols[i][j]
            floor = _height(tree, p.x, p.y) + CLEAR
            p.z = max(p.z, floor)
            # Folds: a few broad ones, off-beat, only where the cloth hangs free.
            w = free[i][j] * t * t
            wave = 0.62 * math.sin(a * 5.0 + 0.7) + 0.38 * math.sin(a * 9.0 + 2.1)
            out = Vector((p.x, p.y, 0.0))
            if out.length > 1e-6:
                p += out.normalized() * (0.0042 * w * wave)
            p.z += 0.0022 * w * math.sin(a * 7.0 + 1.3)
    return [[cols[i][j] for i in range(LON + 1)] for j in range(ROWS + 1)]


def build(mats, matrix: Matrix, colliders):
    rows = drape(colliders, matrix)
    bm = bmesh.new()
    verts = geo.add_rows(bm, rows)
    geo.grid_faces(bm, verts, closed_u=False)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    probe = verts[ROWS // 2][LON // 4]
    if probe.normal.z < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.normal_update()
    hem = [(v.co.copy(), v.normal.copy()) for v in verts[ROWS - 2]][3:-3]
    cape = geo.make_object("R4B_Cape", bm, mats["cape"], matrix, solidify=THICK, subsurf=2)
    stitch = bmesh.new()
    geo.dashes(stitch, [p + n * (THICK + 0.0002) for p, n in hem], [n for _, n in hem], dash=0.0058,
               gap=0.0054, width=0.00095, lift=0.0)
    return [cape, geo.make_object("R4B_CapeStitch", stitch, mats["thread_cape"], matrix, subsurf=1)]
