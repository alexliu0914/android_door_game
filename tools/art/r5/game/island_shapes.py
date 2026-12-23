"""Low-poly parts of the island lane. Positions are in game space, metres; the lane repeats every LENGTH."""
from __future__ import annotations

import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

import army_shapes as sh
from army_shapes import add, finish, g

# Six pillars, twelve road dashes and three pairs of slab rows fit in one length, so nothing breaks at a seam.
LENGTH = 43.2
SEA_Y = -0.95


def _ring(z: float, scale: float) -> tuple[float, float]:
    """A point on a circle: noise read along it repeats every LENGTH and keeps the wanted detail."""
    a, r = math.tau * z / LENGTH, LENGTH * scale / math.tau
    return r * math.cos(a), r * math.sin(a)


def shore(z: float, side: int) -> float:
    """Half width of the land. The approved lane's formula, made periodic; its narrowing with distance
    cannot scroll, so the width is the average of near and far."""
    u, v = _ring(z, 0.085)
    p = Vector((u + side * 9.0, v, 0.0))
    return 9.0 + 2.3 * noise.noise(p) + 0.8 * noise.noise(p * 3.7)


def land_height(x: float, z: float) -> float:
    ax = abs(x)
    t = min(max((ax - (shore(z, 1 if x > 0 else -1) - 2.6)) / 3.4, 0.0), 1.0)
    bumps = 0.10 * noise.noise(Vector((x * 0.7, *_ring(z, 0.7))))
    return 0.05 + bumps * min((ax - 4.9) * 0.8, 1.0) - 2.4 * t * t * (3 - 2 * t)


def patches(z: float, side: int, seed: float) -> float:
    u, v = _ring(z, 0.16)
    return noise.noise(Vector((u, v + side * 5.0, seed)))


# --- the round parts of the approved props, with fewer sides ---------------------------------
def coarse(factor: float, belly: bool = False) -> dict:
    """Replaces the lathe helpers of army_shapes so its robot, posts and crates come out light.
    `belly` treats material 2 as the robot's belly plate. Returns the originals for restore()."""
    old = {k: getattr(sh, k) for k in ("ball", "turned", "pill", "rbox")}

    def sides(n: int) -> int:
        return max(6, round(n * factor))

    def ball(bm, at, r, mi=0, seg=24, rot=None):
        if belly and mi == 2:
            # The robot's belly plate barely breaks through the body; with few sides its outline would fray.
            # A smaller, steeper ball shows the same oval with a clean edge.
            at, r, seg = (0, -0.20, 0.455), (0.115, 0.094, 0.09), 14 / factor
        old["ball"](bm, at, r, mi, sides(seg), rot)

    def turned(bm, profile, at=(0, 0, 0), axis="Z", mi=0, seg=28):
        old["turned"](bm, profile, at, axis, mi, sides(seg))

    def pill(bm, a, b, r0, r1, mi=0, seg=24):
        a, b = Vector(a), Vector(b)
        n, steps = (b - a).length, 2 if factor < 0.5 else 3
        angles = [math.pi / 2 * i / steps for i in range(steps + 1)]
        prof = [(max(r0 * math.sin(t), 1e-3), -r0 * math.cos(t)) for t in angles]
        prof += [(max(r1 * math.cos(t), 1e-3), n + r1 * math.sin(t)) for t in angles]
        turned(bm, prof, a, (b - a).normalized(), mi, seg)

    def rbox(bm, size, at=(0, 0, 0), bevel=0.03, mi=0, seg=3, rot=None):
        old["rbox"](bm, size, at, bevel, mi, 1, rot)

    for k, f in (("ball", ball), ("turned", turned), ("pill", pill), ("rbox", rbox)):
        setattr(sh, k, f)
    return old


def restore(old: dict) -> None:
    for k, f in old.items():
        setattr(sh, k, f)


def decimated(mesh, faces: int, name: str, keep=None):
    """A copy with about this many faces. `keep(position)` protects what must stay round."""
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    mod = obj.modifiers.new("Decimate", "DECIMATE")
    mod.ratio = min(1.0, faces / len(mesh.polygons))
    if keep is not None:
        free = obj.vertex_groups.new(name="free")
        free.add([v.index for v in mesh.vertices if not keep(v.co)], 1.0, "REPLACE")
        mod.vertex_group = free.name
    dg = bpy.context.evaluated_depsgraph_get()
    out = bpy.data.meshes.new_from_object(obj.evaluated_get(dg), depsgraph=dg)
    out.name = name
    bpy.data.objects.remove(obj, do_unlink=True)
    return out


# --- walls -----------------------------------------------------------------------------------
def wall_block(length: float, mats):
    """A kerb block with rounded top edges and no underside."""
    bm = bmesh.new()
    prof = ((-0.21, -0.02), (-0.21, 0.34), (-0.15, 0.40), (0.15, 0.40), (0.21, 0.34), (0.21, -0.02))
    rows = [[bm.verts.new((x, y, z)) for x, z in prof] for y in (-length / 2, length / 2)]
    for i in range(5):
        bm.faces.new((rows[0][i], rows[1][i], rows[1][i + 1], rows[0][i + 1]))
    for r in rows:
        bm.faces.new(r)
    return finish("BlockLow", bm, mats, False)


def pillar(mats, simple: bool):
    """mats: post, cap, golden band."""
    bm = bmesh.new()
    bands = [(0.30, -0.02, 0.30, 0.51, 0), (0.315, 0.51, 0.315, 0.61, 2), (0.30, 0.61, 0.30, 0.69, 0),
             (0.36, 0.69, 0.36, 0.77, 1), (0.36, 0.77, 0.31, 0.815, 1)]
    if simple:
        bands = [(0.30, -0.02, 0.30, 0.51, 0), (0.30, 0.51, 0.30, 0.69, 2), (0.36, 0.69, 0.36, 0.80, 1)]
    ring = ((-1, -1), (1, -1), (1, 1), (-1, 1))
    for r0, h0, r1, h1, mi in bands:
        a = [bm.verts.new((r0 * x, r0 * y, h0)) for x, y in ring]
        b = [bm.verts.new((r1 * x, r1 * y, h1)) for x, y in ring]
        for i in range(4):
            bm.faces.new((a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i])).material_index = mi
    bm.faces.new([bm.verts.new((bands[-1][2] * x, bands[-1][2] * y, bands[-1][3])) for x, y in ring]).material_index = 1
    mesh = bpy.data.meshes.new("PillarLow")
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    return mesh


# --- plants ----------------------------------------------------------------------------------
def _raw(name: str, bm, mats):
    """finish() without turning loose leaves over: they already face up or outwards."""
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    return mesh


def _facing(bm, quad, towards, mi):
    a, b, c = quad[0], quad[1], quad[2]
    if (b - a).cross(c - a).dot(towards) < 0:
        quad = quad[::-1]
    f = bm.faces.new([bm.verts.new(q) for q in quad])
    f.material_index = mi
    return f


def bush(seed: int, mats, simple: bool, size: float = 0.6):
    """The approved round bush: a dark core and leaves. Fewer and bigger leaves cover it as well."""
    rnd = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
    off = Vector((seed * 3.1, seed * 1.7, 0.0))
    for v in bm.verts:
        d = v.co.normalized()
        r = size * (0.86 + 0.30 * noise.noise(d * 1.6 + off))
        v.co = Vector((d.x * r * 1.12, d.y * r * 1.12, 0.42 * size + d.z * r * 0.95))
    low = [f for f in bm.faces if f.calc_center_median().z < 0.05 * size]
    bmesh.ops.delete(bm, geom=low, context="FACES")
    # Leaves in even steps over the upper part (a sunflower spiral), jittered.
    count = 10 if simple else 34
    if simple:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index % 9 == 8], context="FACES")
    for i in range(count):
        up = 1.0 - 1.12 * (i + 0.5) / count
        a = i * 2.39996 + rnd.uniform(-0.35, 0.35)
        flat = math.sqrt(max(1.0 - up * up, 0.0))
        d = Vector((flat * math.cos(a), flat * math.sin(a), up))
        r = size * (0.92 + 0.30 * noise.noise(d * 1.6 + off)) * rnd.uniform(0.94, 1.12)
        p = Vector((d.x * r * 1.12, d.y * r * 1.12, 0.42 * size + d.z * r * 0.95))
        u = Matrix.Rotation(rnd.uniform(0, math.tau), 3, d) @ d.orthogonal().normalized()
        v = d.cross(u)
        n = size * rnd.uniform(0.44, 0.58) * (1.4 if simple else 1.0)
        w, lift = n * (0.46 if simple else 0.38), d * n * rnd.uniform(0.15, 0.5)
        _facing(bm, [p - u * 0.45 * n, p + v * w - u * 0.08 * n + lift * 0.4, p + u * 0.68 * n + lift * 0.3, p - v * w - u * 0.08 * n + lift * 0.4], d,
                rnd.randrange(1, len(mats)))
    return _raw(f"BushLow{seed}", bm, mats)


def plant(seed: int, mats, simple: bool, size: float = 0.8):
    rnd = random.Random(seed)
    bm = bmesh.new()
    leaves, steps = (5, 1) if simple else (9, 2)
    for i in range(leaves):
        inner = i / leaves
        n = size * rnd.uniform(0.8, 1.1) * (1.0 - 0.35 * inner)
        yaw = i * 2.4 + rnd.uniform(-0.3, 0.3)
        out, side = Vector((math.cos(yaw), math.sin(yaw), 0)), Vector((-math.sin(yaw), math.cos(yaw), 0))
        width, rise, droop = n * rnd.uniform(0.40, 0.50), n * (0.45 + 0.75 * inner), n * rnd.uniform(0.35, 0.65)
        mi = rnd.randrange(len(mats))
        pts = []
        for k in range(steps + 1):
            t = k / steps
            w = 0.5 * width * (0.3, 1.0, 0.0)[k] if not simple else 0.5 * width * (1.0 - t)
            c = out * n * t + Vector((0, 0, 0.03 + rise * t - droop * t * t))
            pts.append((c, side * w + Vector((0, 0, w * 0.25)), side * -w + Vector((0, 0, w * 0.25))))
        for (c0, a0, b0), (c1, a1, b1) in zip(pts[:-1], pts[1:]):
            for s0, s1 in ((a0, a1), (b0, b1)):
                quad = [c0, c0 + s0, c1 + s1, c1] if s1.length > 1e-6 else [c0, c0 + s0, c1]
                _facing(bm, quad, Vector((0, 0, 1)), mi)
    return _raw(f"PlantLow{seed}", bm, mats)


def flower(mats):
    bm = bmesh.new()
    up = Vector((0, 0, 1))
    for i in range(5):
        a = i * math.tau / 5
        out, side = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        _facing(bm, [Vector((0, 0, 0)), out * 0.10 + side * 0.09 + up * 0.05, out * 0.19 + up * 0.03, out * 0.10 - side * 0.09 + up * 0.05], up, 0)
    for i in range(3):
        a, b = (Vector((0.028 * math.cos(t), 0.028 * math.sin(t), 0.02)) for t in (i * math.tau / 3, (i + 1) * math.tau / 3))
        _facing(bm, [a, b, Vector((0.02, 0, 0.14))], a + b, 1)
    return _raw("FlowerLow", bm, mats)


def palm(seed: int, mats, height: float, lean: float, simple: bool):
    """The approved palm with a six sided trunk and one triangle per leaflet. mats as army_shapes.palm."""
    rnd = random.Random(seed)
    bm = bmesh.new()
    sway = bm.verts.layers.float.new("sway")
    seg, steps = (4, 3) if simple else (6, 9)
    rings = []
    for i in range(steps + 1):
        t = i / steps
        c = Vector((lean * t * t, 0.15 * math.sin(t * 2), height * t))
        r = (0.20 - 0.085 * t + 0.08 * max(0.0, 0.12 - t) * 8) * (1.0 + (0.10 if i % 2 else -0.04))
        ring = [bm.verts.new(c + Vector((r * math.cos(a), r * math.sin(a), 0))) for a in (math.tau * k / seg for k in range(seg))]
        for v in ring:
            v[sway] = 0.35 * t * t
        rings.append(ring)
    for a, b in zip(rings[:-1], rings[1:]):
        for i in range(seg):
            bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i])).smooth = True
    top = Vector((lean, 0.15 * math.sin(2), height))
    count, joints = (9, 4) if simple else (11, 10)
    for i in range(count):
        yaw = i * math.tau / count + rnd.uniform(-0.12, 0.12)
        out, side = Vector((math.cos(yaw), math.sin(yaw), 0)), Vector((-math.sin(yaw), math.cos(yaw), 0))
        n, rise, droop = rnd.uniform(1.9, 2.4), rnd.uniform(0.55, 1.15), rnd.uniform(1.5, 2.1)
        spine = [top + out * n * t + Vector((0, 0, rise * t - droop * t * t)) for t in (k / joints for k in range(joints + 1))]
        for k in range(1, joints + 1):
            t = k / joints
            w = 0.66 * math.sin(math.pi * min(0.16 + t * 0.80, 1.0)) ** 0.7
            ahead = (spine[k] - spine[k - 1]).normalized()
            a, b = spine[k - 1], spine[k]
            for s in (-1, 1):
                tip = (a + b) / 2 + side * s * w + ahead * w * 0.55 - Vector((0, 0, w * 0.42))
                # The leaflet stays wide near its root, so the crown is closed and only its rim is ragged.
                rim = b.lerp(tip, 0.55) + ahead * 0.08
                f = _facing(bm, [a, b, rim, tip], Vector((0, 0, 1)), 2 + i % 2)
                for v in f.verts:
                    v[sway] = 0.35 + 0.65 * t
    return _raw(f"PalmLow{seed}", bm, mats)


def crate(mats, simple: bool):
    """0.9 m crate: a plank cube in a proud frame."""
    bm = bmesh.new()
    s, t = 0.9, 0.12

    def box(size, at, mi, rot=None):
        k = len(bm.faces)
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(at) @ (rot or Matrix()) @ Matrix.Diagonal((*size, 1.0)))
        bm.faces.ensure_lookup_table()
        for f in bm.faces[k:]:
            f.material_index = mi

    if simple:
        box((s, s, s), (0, 0, s / 2), 1)
        return finish("CrateFar", bm, mats, False)
    h = s / 2 - t / 2
    # Planks and braces end at the frame: corners hidden inside it would be baked black.
    a, deep = s / 2 - t, 0.02
    middle = Matrix.Translation((0, 0, s / 2))
    sides = [Matrix.Rotation(k * math.pi / 2, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "X") for k in range(4)]
    for k, turn in enumerate([Matrix(), *sides]):
        shapes = [(((-a, -a), (a, -a), (a, a), (-a, a)), s / 2 - deep, 1)]
        if k > 0:
            c = a - 0.11
            shapes.append((((-a, -a), (-c, -a), (a, c), (a, a), (c, a), (-a, -c)), s / 2 - 0.004, 0))
        for outline, out, mi in shapes:
            bm.faces.new([bm.verts.new(middle @ turn @ Vector((x, y, out))) for x, y in outline]).material_index = mi
    for a in (-h, h):
        for b in (-h, h):
            box((t, t, s), (a, b, s / 2), 0)
        box((s - 2 * t, t, t), (0, a, s - t / 2), 0)
        box((t, s - 2 * t, t), (a, 0, s - t / 2), 0)
        box((s - 2 * t, t, t), (0, a, t / 2), 0)
        box((t, s - 2 * t, t), (a, 0, t / 2), 0)
    mesh = finish("CrateLow", bm, mats, False)
    # Loose plank squares have no outside of their own.
    for p in mesh.polygons:
        if p.normal.dot(p.center - Vector((0, 0, s / 2))) < -0.2:
            p.flip()
    return mesh


# --- land ------------------------------------------------------------------------------------
def terrain(material, simple: bool):
    across = (0.0, 0.3, 0.55, 0.75, 0.9, 1.0) if simple else (0.0, 0.2, 0.4, 0.55, 0.66, 0.75, 0.83, 0.91, 1.0)
    rows_n = 18 if simple else 36
    bm = bmesh.new()
    for side in (-1, 1):
        rows = []
        for k in range(rows_n + 1):
            z = -LENGTH * k / rows_n
            edge = shore(z, side) - 0.3
            xs = [side * (4.85 + (edge - 4.85) * t) for t in across]
            rows.append([bm.verts.new(g(x, land_height(x, z), z)) for x in xs])
        for a, b in zip(rows[:-1], rows[1:]):
            for i in range(len(across) - 1):
                bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    mesh = finish("LandLow", bm, [material])
    # An open sheet has no outside, so "outside" may come out as downwards, on either shore alone.
    for p in mesh.polygons:
        if p.normal.z < 0:
            p.flip()
    return add("Land", mesh)
