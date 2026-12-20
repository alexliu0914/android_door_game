"""Head, hair, helmet, stripe and ear cups of the R3 infantry. Built in rest coordinates and
moved by the head frame."""

from __future__ import annotations

import math

import bmesh
from mathutils import Matrix, Vector

from . import geo, spec

LON = 40
FACE_UV = spec.FACE_UV


def _smooth(edge0: float, edge1: float, x: float) -> float:
    t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def build_head(mats, matrix: Matrix):
    """An ellipsoid with fuller cheeks and a flatter face, UV mapped from the front."""
    bm = bmesh.new()
    cx, cy, cz = spec.HEAD_C
    rx, ry, rz = spec.HEAD_R
    rings = []
    lat = 12
    for j in range(1, lat):
        theta = math.pi * j / lat
        z = math.cos(theta)
        r = math.sin(theta)
        row = []
        # Cheeks: the lower half is wider and squarer than the top.
        cheek = 1.0 + 0.09 * _smooth(0.1, -0.6, z)
        for x, y in geo.superellipse(24, r, r, 2.0 + 0.5 * _smooth(0.2, -0.6, z)):
            front = 1.0 - 0.05 * max(-y, 0.0) ** 2
            row.append(Vector((cx + rx * x * cheek, cy + ry * y * front, cz + rz * z)))
        rings.append(row)
    geo.loft(bm, rings, start=(cx, cy, cz + rz), end=(cx, cy, cz - rz))
    uv = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            loop[uv].uv = (0.5 + (co.x - cx) / FACE_UV[0], 0.5 + (co.z - cz) / FACE_UV[1])
    head = geo.make_object("R3_Head", bm, mats["skin"], matrix)

    nose = bmesh.new()
    geo.lathe(nose, [(0.0, 0.012), (0.008, 0.0095), (0.0115, 0.004), (0.011, -0.003), (0.0, -0.006)],
              (cx, cy - ry * 0.985, cz - 0.004), (0.0, -1.0, 0.12), n=12)
    return [head, geo.make_object("R3_Nose", nose, mats["skin_plain"], matrix)]


def build_hair(mats, matrix: Matrix):
    """Hair round the sides and back of the head, which shows under the helmet rim. The face and
    forehead are left bare."""
    bm = bmesh.new()
    cx, cy, cz = spec.HEAD_C
    rx, ry, rz = (r * 1.045 for r in spec.HEAD_R)
    rows = []
    lat, lon = 9, 20
    for j in range(lat + 1):
        theta = math.pi * (0.10 + 0.76 * j / lat)
        row = []
        for i in range(lon + 1):
            # From one temple round the back to the other.
            a = math.radians(50.0 + 260.0 * i / lon)
            row.append(Vector((cx + rx * 1.02 * math.sin(theta) * math.sin(a),
                               cy + 0.006 - ry * math.sin(theta) * math.cos(a),
                               cz + rz * math.cos(theta))))
        rows.append(row)
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    # Thick enough to fill the space between the head and the helmet lining.
    return geo.make_object("R3_Hair", bm, mats["hair"], matrix, solidify=0.024)


def helmet_point(lon: float, theta: float, grow: float = 0.0) -> Vector:
    """A point on the helmet shell. lon is from the front towards +X, theta from the top."""
    cx, cy, cz = spec.HELMET_C
    rx, ry, rz = (r + grow for r in spec.HELMET_R)
    # Slightly flatter on top and fuller at the back, as in the side view.
    s = math.sin(theta)
    back = 1.0 + 0.03 * max(math.cos(lon + math.pi), 0.0) * s
    return Vector((cx + rx * s * math.sin(lon), cy - ry * s * math.cos(lon) * back,
                   cz + rz * (math.cos(theta) * 0.985 + 0.015)))


def rim_theta(lon: float) -> float:
    """How far down the shell reaches: short over the face, long at the sides and back."""
    wrapped = abs((lon + math.pi) % math.tau - math.pi)
    half = math.radians(spec.HELMET_FACE_HALF_DEG)
    open_face = 1.0 - _smooth(half * 0.86, half * 1.16, wrapped)
    rim = math.radians(spec.HELMET_RIM_DEG) - math.radians(5.0) * _smooth(1.9, 3.14, wrapped)
    return rim + (math.radians(spec.HELMET_FACE_DEG) - rim) * open_face


def build_helmet(mats, matrix: Matrix):
    bm = bmesh.new()
    lat = 10
    rings = []
    for j in range(1, lat + 1):
        row = []
        for i in range(LON):
            lon = math.tau * i / LON
            row.append(helmet_point(lon, rim_theta(lon) * j / lat))
        rings.append(row)
    geo.loft(bm, rings, start=helmet_point(0.0, 0.0))
    shell = geo.make_object("R3_Helmet", bm, mats["helmet"], matrix, solidify=-spec.HELMET_THICK)

    # A rolled edge all round, swelling into a short brim over the face.
    roll = bmesh.new()
    path, radii = [], []
    for i in range(LON * 2):
        lon = math.tau * i / (LON * 2)
        wrapped = abs((lon + math.pi) % math.tau - math.pi)
        brim = 1.0 - _smooth(0.25, 0.95, wrapped)
        point = helmet_point(lon, rim_theta(lon), -spec.HELMET_THICK * 0.5)
        point += Vector((0.0, -0.007 * brim, -0.002 * brim))
        path.append(point)
        radii.append((0.0115 + 0.006 * brim, 0.0115 + 0.005 * brim))
    rings = []
    centre = Vector(spec.HELMET_C)
    for k, point in enumerate(path):
        tangent = (path[(k + 1) % len(path)] - path[k - 1]).normalized()
        outward = (point - centre)
        outward = (outward - tangent * outward.dot(tangent)).normalized()
        rings.append(geo.ring(point, outward, tangent.cross(outward), 8, radii[k][0], radii[k][1]))
    geo.grid_faces(roll, geo.add_rows(roll, rings), closed_u=True, closed_v=True)
    rim = geo.make_object("R3_HelmetRim", roll, mats["helmet"], matrix, subsurf=1)
    return [shell, rim, *build_stripe(mats, matrix)]


def build_stripe(mats, matrix: Matrix):
    """A padded band following the shell from the brim over the top to the back rim."""
    bm = bmesh.new()
    half = spec.STRIPE_HALF
    start = -rim_theta(0.0) + math.radians(3.0)
    end = rim_theta(math.pi) - math.radians(3.0)
    steps = 30
    rx = spec.HELMET_R[0]
    rows, edge_l, edge_r, normals = [], [], [], []
    centre = Vector(spec.HELMET_C)
    for j in range(steps + 1):
        phi = start + (end - start) * j / steps
        # Narrower towards the brim and the back rim, like the reference.
        width = half * (1.0 - 0.16 * (abs(phi) / math.pi * 1.6) ** 2)
        row = []
        for k in range(5):
            x = width * (k / 2.0 - 1.0)
            ratio = math.sqrt(max(1.0 - (x / rx) ** 2, 0.0))
            lon = 0.0 if phi < 0 else math.pi
            on_meridian = helmet_point(lon, abs(phi), 0.0015)
            point = centre + Vector((0.0, (on_meridian.y - centre.y) * ratio,
                                     (on_meridian.z - centre.z) * ratio))
            point.x = centre.x + x
            row.append(point)
        rows.append(row)
        edge_l.append(row[0] + Vector((-0.006, 0.0, 0.0)))
        edge_r.append(row[4] + Vector((0.006, 0.0, 0.0)))
        normals.append((row[2] - centre).normalized())
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    band = geo.make_object("R3_HelmetStripe", bm, mats["stripe"], matrix, solidify=0.0045)
    stitch = bmesh.new()
    inset_l = [row[0] + Vector((0.006, 0.0, 0.0)) + n * 0.0046 for row, n in zip(rows, normals)]
    inset_r = [row[4] - Vector((0.006, 0.0, 0.0)) + n * 0.0046 for row, n in zip(rows, normals)]
    geo.dashes(stitch, inset_l, normals, dash=0.008, gap=0.006, width=0.0014, lift=0.0)
    geo.dashes(stitch, inset_r, normals, dash=0.008, gap=0.006, width=0.0014, lift=0.0)
    seam = geo.make_object("R3_StripeStitch", stitch, mats["thread"], matrix, subsurf=1)
    return [band, seam]


def build_ears(mats, matrix: Matrix):
    """Ear cups: a blue housing, a gold outer ring, a groove and a domed gold centre."""
    out = []
    ex, ey, ez = spec.EAR_C
    depth = spec.EAR_OUT - ex
    r, g = spec.EAR_R, spec.EAR_GOLD_R
    for side in (1, -1):
        bm = bmesh.new()
        # (radius, distance out along the ear axis); materials: 0 housing, 1 gold, 2 groove.
        profile = [
            (r * 0.80, -0.020), (r, -0.004), (r, depth * 0.42), (r * 0.93, depth * 0.62),
            (g * 1.10, depth * 0.70), (g * 1.08, depth * 0.94), (g * 0.96, depth * 1.02),
            (g * 0.78, depth * 1.02), (g * 0.74, depth * 0.90), (g * 0.66, depth * 0.90),
            (g * 0.62, depth * 1.00), (g * 0.36, depth * 1.07), (0.0, depth * 1.09),
        ]
        spans = [0, 0, 0, 0, 1, 1, 1, 1, 2, 1, 1, 1]
        geo.lathe(bm, profile, (ex * side, ey, ez), (float(side), 0.0, 0.0), n=32, mats=spans)
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R3_Ear_{tag}", bm, [mats["helmet"], mats["gold"],
                                                         mats["gold_dark"]], matrix))
    return out
