"""Small mesh and material helpers for the army environments. Positions are in game space."""
from __future__ import annotations

import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector


def g(x: float, y: float, z: float) -> Vector:
    """Game (x right, y up, z to the camera) to Blender."""
    return Vector((-x, z, y))


def srgb(r, g_=None, b=None) -> tuple:
    if isinstance(r, str):
        h = r.lstrip("#")
        r, g_, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in (r, g_, b)) + (1.0,)


def mat(name: str, colour, rough=0.6, metal=0.0, coat=0.0, emit=0.0, spec=0.5):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = m.node_tree.nodes["Principled BSDF"]
    c = srgb(colour) if isinstance(colour, str) else colour
    n.inputs["Base Color"].default_value = c
    n.inputs["Roughness"].default_value = rough
    n.inputs["Metallic"].default_value = metal
    n.inputs["Coat Weight"].default_value = coat
    n.inputs["Specular IOR Level"].default_value = spec
    if emit:
        n.inputs["Emission Color"].default_value = c
        n.inputs["Emission Strength"].default_value = emit
    m.diffuse_color = c
    return m


def nodes(m):
    t = m.node_tree
    return t, t.nodes, t.links.new, t.nodes["Principled BSDF"]


def add(name: str, mesh, at=(0, 0, 0), yaw: float = 0.0, scale=1.0, tilt=(0.0, 0.0)):
    obj = bpy.data.objects.new(name, mesh)
    s = (scale,) * 3 if isinstance(scale, (int, float)) else scale
    obj.matrix_world = (Matrix.Translation(g(*at)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(tilt[0], 4, "X")
                        @ Matrix.Rotation(tilt[1], 4, "Y") @ Matrix.Diagonal((*s, 1.0)))
    bpy.context.scene.collection.objects.link(obj)
    obj["env"] = 1
    return obj


def finish(name: str, bm, mats, smooth=True):
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    if smooth:
        mesh.shade_smooth()
    return mesh


def _tag(bm, before: int, mi: int) -> None:
    bm.faces.ensure_lookup_table()
    for f in bm.faces[before:]:
        f.material_index = mi


def ball(bm, at, r, mi=0, seg=24, rot=None):
    """Ellipsoid in Blender axes."""
    r = (r,) * 3 if isinstance(r, (int, float)) else r
    k = len(bm.faces)
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=seg // 2, radius=1.0,
                              matrix=Matrix.Translation(at) @ (rot or Matrix()) @ Matrix.Diagonal((*r, 1.0)))
    _tag(bm, k, mi)


def turned(bm, profile, at=(0, 0, 0), axis="Z", mi=0, seg=28):
    """Lathe of (radius, height) pairs about an axis; round the profile yourself."""
    k = len(bm.faces)
    rot = {"Z": Matrix(), "X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Y": Matrix.Rotation(-math.pi / 2, 4, "X")}[axis] \
        if isinstance(axis, str) else Vector(axis).to_track_quat("Z", "Y").to_matrix().to_4x4()
    m = Matrix.Translation(at) @ rot
    rows = [[bm.verts.new(m @ Vector((r * math.cos(a), r * math.sin(a), h)))
             for a in (math.tau * i / seg for i in range(seg))] for r, h in profile]
    for a, b in zip(rows[:-1], rows[1:]):
        for i in range(seg):
            bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    bm.faces.new(rows[0][::-1])
    bm.faces.new(rows[-1])
    _tag(bm, k, mi)


def pill(bm, a, b, r0, r1, mi=0, seg=24):
    """A capsule from a to b with end radii r0, r1."""
    a, b = Vector(a), Vector(b)
    n = (b - a).length
    prof = [(max(r0 * math.sin(t), 1e-4), -r0 * math.cos(t)) for t in (math.pi / 2 * i / 6 for i in range(7))]
    prof += [(max(r1 * math.cos(t), 1e-4), n + r1 * math.sin(t)) for t in (math.pi / 2 * i / 6 for i in range(7))]
    turned(bm, prof, a, (b - a).normalized(), mi, seg)


def rbox(bm, size, at=(0, 0, 0), bevel=0.03, mi=0, seg=3, rot=None):
    """Rounded box in Blender axes, centred on `at`."""
    k = len(bm.faces)
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0, matrix=Matrix.Diagonal((*size, 1.0)))
    bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=seg, profile=0.5, affect="EDGES")
    m = Matrix.Translation(at) @ (rot or Matrix())
    verts = {v: bm.verts.new(m @ v.co) for v in tmp.verts}
    for f in tmp.faces:
        bm.faces.new([verts[v] for v in f.verts])
    tmp.free()
    _tag(bm, k, mi)


def leaf(bm, root, yaw, length, width, rise, droop, mi=0, steps=6, fold=0.25):
    """One curved leaf growing outwards from root (Blender axes, z up)."""
    k = len(bm.faces)
    out, side = Vector((math.cos(yaw), math.sin(yaw), 0)), Vector((-math.sin(yaw), math.cos(yaw), 0))
    rows = []
    for i in range(steps + 1):
        t = i / steps
        w = width * (math.sin(math.pi * min(t * 0.92 + 0.08, 1.0)) ** 0.75) * 0.5
        c = Vector(root) + out * length * t + Vector((0, 0, rise * t - droop * t * t))
        lift = Vector((0, 0, w * fold))
        rows.append([bm.verts.new(c - side * w + lift), bm.verts.new(c), bm.verts.new(c + side * w + lift)])
    for a, b in zip(rows[:-1], rows[1:]):
        for j in (0, 1):
            bm.faces.new((a[j], a[j + 1], b[j + 1], b[j]))
    _tag(bm, k, mi)


# --- ready made things -----------------------------------------------------------------------
def plant(seed: int, mats, leaves=15, size=0.8):
    rnd = random.Random(seed)
    bm = bmesh.new()
    for i in range(leaves):
        inner = i / leaves
        n = size * rnd.uniform(0.75, 1.1) * (1.0 - 0.35 * inner)
        leaf(bm, (0, 0, 0.03), i * 2.4 + rnd.uniform(-0.3, 0.3), n, n * rnd.uniform(0.36, 0.48),
             n * (0.45 + 0.75 * inner), n * rnd.uniform(0.35, 0.65), mi=rnd.randrange(len(mats)))
    return finish(f"Plant{seed}", bm, mats)


def bush(seed: int, mats, size=0.6):
    """A round bush: a dark core covered with small leaves."""
    rnd = random.Random(seed)
    bm = bmesh.new()
    blobs = [(Vector((rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), 0.45)) * size, size * rnd.uniform(0.5, 0.75)) for _ in range(4)]
    for c, r in blobs:
        ball(bm, c, r * 0.86, 0, 14)
        for _ in range(110):
            d = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0.35, 1))).normalized()
            p = c + d * r * rnd.uniform(0.82, 1.0)
            u = d.orthogonal().normalized()
            u = Matrix.Rotation(rnd.uniform(0, math.tau), 3, d) @ u
            v = d.cross(u)
            n, w = size * 0.24, size * 0.13
            lift = d * n * 0.45
            quad = [p - u * 0.2 * n, p + v * w + lift * 0.5, p + u * n + lift * 0.4, p - v * w + lift * 0.5]
            f = bm.faces.new([bm.verts.new(q) for q in quad])
            f.material_index = rnd.randrange(1, len(mats))
    mesh = bpy.data.meshes.new(f"Bush{seed}")
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    mesh.shade_smooth()
    return mesh


def flower(mats):
    """Five round petals and a golden stamen, facing up and outwards."""
    bm = bmesh.new()
    for i in range(5):
        a = i * math.tau / 5
        leaf(bm, (0, 0, 0), a, 0.17, 0.17, 0.09, 0.08, 0, 5, 0.15)
    pill(bm, (0, 0, 0), (0.02, 0, 0.13), 0.012, 0.02, 1, 10)
    return finish("Flower", bm, mats)


def palm(seed: int, mats, height=4.6, lean=0.9):
    """mats: trunk, coconut, two leaf greens."""
    rnd = random.Random(seed)
    bm = bmesh.new()
    rings, seg = [], 14
    steps = 44
    for i in range(steps + 1):
        t = i / steps
        c = Vector((lean * t * t, 0.15 * math.sin(t * 2), height * t))
        r = (0.20 - 0.085 * t + 0.10 * max(0.0, 0.12 - t) * 4) * (1.0 + 0.11 * (1 - (i % 4) / 3.0))
        rings.append([bm.verts.new(c + Vector((r * math.cos(a), r * math.sin(a), 0)))
                      for a in (math.tau * k / seg for k in range(seg))])
    for a, b in zip(rings[:-1], rings[1:]):
        for i in range(seg):
            bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    top = Vector((lean, 0.15 * math.sin(2), height))
    for i in range(4):
        a = i * math.tau / 4 + 0.4
        ball(bm, top + Vector((0.17 * math.cos(a), 0.17 * math.sin(a), -0.16)), 0.13, 1, 14)
    count = 11
    for i in range(count):
        yaw = i * math.tau / count + rnd.uniform(-0.12, 0.12)
        out, side = Vector((math.cos(yaw), math.sin(yaw), 0)), Vector((-math.sin(yaw), math.cos(yaw), 0))
        n, rise, droop = rnd.uniform(1.9, 2.4), rnd.uniform(0.55, 1.15), rnd.uniform(1.5, 2.1)
        spine = [top + out * n * t + Vector((0, 0, rise * t - droop * t * t)) for t in (k / 18 for k in range(19))]
        mi = 2 + i % 2
        for k in range(1, 19):
            t = k / 18
            w = 0.62 * math.sin(math.pi * min(0.16 + t * 0.84, 1.0)) ** 0.7
            ahead = (spine[k] - spine[k - 1]).normalized()
            for s in (-1, 1):
                a, b = spine[k - 1], spine[k]
                tip = (a + b) / 2 + side * s * w + ahead * w * 0.55 - Vector((0, 0, w * 0.42))
                mid = (a + b) / 2 + side * s * w * 0.5 + ahead * w * 0.2 - Vector((0, 0, w * 0.08))
                va, vb, vt = bm.verts.new(a), bm.verts.new(b), bm.verts.new(tip)
                m1, m2 = bm.verts.new(mid - ahead * 0.045), bm.verts.new(mid + ahead * 0.055)
                for f in (bm.faces.new((va, vb, m2, m1)), bm.faces.new((m1, m2, vt))):
                    f.material_index = mi
    mesh = bpy.data.meshes.new(f"Palm{seed}")
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    mesh.shade_smooth()
    return mesh


def rock(seed: int, material, squash=0.75, detail=4, rough=0.42):
    from mathutils import noise

    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1.0)
    off = Vector((seed * 7.3, seed * 3.1, seed * 1.7))
    for v in bm.verts:
        d = v.co.normalized()
        # Cell noise gives broad facets, like a chunky toy boulder.
        cell = noise.voronoi(d * 1.7 + off, distance_metric="DISTANCE")[0][0]
        r = 1.0 + rough * (cell - 0.45) + 0.12 * noise.noise(d * 3.1 + off)
        v.co = Vector((d.x * r, d.y * r, d.z * r * squash))
    return finish(f"Rock{seed}", bm, [material])


def robot(mats):
    """Round red toy robot, 1.0 m tall, facing -Y. mats: red, dark, cream, eye glow, steel."""
    bm = bmesh.new()
    for s in (-1, 1):
        pill(bm, (0.17 * s, 0, 0.16), (0.16 * s, 0, 0.30), 0.075, 0.085, 1)
        ball(bm, (0.175 * s, -0.035, 0.085), (0.125, 0.165, 0.10), 0)
        turned(bm, [(0.120, 0.0), (0.135, 0.012), (0.135, 0.035), (0.12, 0.045)], (0.175 * s, -0.035, 0.0), "Z", 1)
        ball(bm, (0.345 * s, 0, 0.535), 0.115, 0)
        pill(bm, (0.40 * s, -0.01, 0.50), (0.455 * s, -0.05, 0.385), 0.058, 0.062, 1)
        pill(bm, (0.462 * s, -0.06, 0.37), (0.468 * s, -0.10, 0.285), 0.098, 0.115, 0)
        turned(bm, [(0.108, -0.018), (0.118, -0.008), (0.118, 0.008), (0.108, 0.018)], (0.463 * s, -0.068, 0.355),
               (0.006 * s, -0.04, -0.085), 4)
    ball(bm, (0, 0, 0.47), (0.31, 0.275, 0.255), 0, 36)
    ball(bm, (0, -0.085, 0.45), (0.205, 0.205, 0.165), 2, 32)
    turned(bm, [(0.055, 0.0), (0.062, 0.008), (0.062, 0.022), (0.05, 0.03)], (0, -0.275, 0.46), "Y", 4)
    ball(bm, (0, -0.292, 0.46), (0.042, 0.02, 0.042), 3, 16)
    turned(bm, [(0.20, 0.0), (0.225, 0.012), (0.225, 0.04), (0.20, 0.052)], (0, 0, 0.655), "Z", 4, 36)
    ball(bm, (0, 0, 0.75), (0.235, 0.225, 0.185), 0, 36)
    ball(bm, (0, -0.075, 0.755), (0.185, 0.165, 0.085), 1, 28)
    for s in (-1, 1):
        ball(bm, (0.075 * s, -0.222, 0.76), (0.043, 0.022, 0.040), 3, 16)
        turned(bm, [(0.05, 0.0), (0.06, 0.01), (0.06, 0.035), (0.045, 0.05)], (0.215 * s, 0, 0.76), (s, 0, 0), 4)
    pill(bm, (0, 0, 0.92), (0, 0, 0.965), 0.014, 0.014, 4, 10)
    ball(bm, (0, 0, 0.975), 0.03, 3, 14)
    return finish("Robot", bm, mats)


def crate(mats):
    """0.9 m wooden crate: planks inside a rounded frame."""
    bm = bmesh.new()
    s, t = 0.9, 0.1
    rbox(bm, (s - 0.06,) * 3, (0, 0, s / 2), 0.02, 1)
    h = s / 2 - t / 2
    for a in (-h, h):
        for b in (-h, h):
            rbox(bm, (t, t, s), (a, b, s / 2), 0.015, 0, 2)
            rbox(bm, (s, t, t), (0, a, s / 2 + b), 0.015, 0, 2)
            rbox(bm, (t, s, t), (a, 0, s / 2 + b), 0.015, 0, 2)
    for y in (-1, 1):
        rbox(bm, (s * 1.18, t * 0.7, t * 0.9), (0, y * (h + 0.004), s / 2), 0.012, 0, 2, Matrix.Rotation(0.78, 4, "Y"))
        rbox(bm, (t * 0.7, s * 1.18, t * 0.9), (y * (h + 0.004), 0, s / 2), 0.012, 0, 2, Matrix.Rotation(0.78, 4, "X"))
    return finish("Crate", bm, mats)
