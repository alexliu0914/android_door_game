"""Cape, backpack, belt, straps and buckles of the R3 infantry, in torso rest coordinates."""

from __future__ import annotations

import math

import bmesh
from mathutils import Matrix, Vector

from . import geo, spec
from .body import torso_at_x, torso_point, torso_ring


def buckle(bm, width: float, height: float, wire: float, matrix: Matrix, prong: bool = True) -> None:
    """A rounded rectangular frame in the local XZ plane, facing local -Y."""
    corner = min(width, height) * 0.28
    path = []
    hw, hh = width * 0.5 - corner, height * 0.5 - corner
    for cx, cz, start in ((hw, hh, 0.0), (-hw, hh, 90.0), (-hw, -hh, 180.0), (hw, -hh, 270.0)):
        for k in range(4):
            a = math.radians(start + 90.0 * k / 3)
            path.append(Vector((cx + corner * math.cos(a), 0.0, cz + corner * math.sin(a))))
    rings = []
    count = len(path)
    for i, point in enumerate(path):
        tangent = (path[(i + 1) % count] - path[i - 1]).normalized()
        outward = Vector((0.0, -1.0, 0.0))
        rings.append([matrix @ p for p in geo.ring(point, outward, tangent.cross(outward), 6,
                                                   wire, wire * 1.15, 2.6)])
    geo.grid_faces(bm, geo.add_rows(bm, rings), closed_u=True, closed_v=True)
    if prong:
        a = matrix @ Vector((-width * 0.5, -wire * 0.6, 0.0))
        b = matrix @ Vector((width * 0.12, -wire * 0.9, 0.0))
        geo.tube(bm, [a, a.lerp(b, 0.5), b], [wire * 0.75] * 3, n=6, ref=matrix.col[2].to_3d())


def surface_frame(point: Vector, normal: Vector, up=(0.0, 0.0, 1.0)) -> Matrix:
    """Local +X across, -Y out of the surface, +Z up."""
    y = -normal.normalized()
    up = Vector(up)
    x = y.cross(up - y * up.dot(y)).normalized()
    m = Matrix((x, y, x.cross(y))).transposed().to_4x4()
    m.translation = point
    return m


def build_belt(mats, matrix: Matrix):
    bm = bmesh.new()
    z, h = spec.BELT_Z, spec.BELT_H * 0.5
    rings = [torso_ring(z - h, 0.001, 28), torso_ring(z - h, 0.0085, 28),
             torso_ring(z + h, 0.0085, 28), torso_ring(z + h, 0.001, 28)]
    geo.loft(bm, rings)
    belt = geo.make_object("R3_Belt", bm, mats["belt"], matrix, bevel=0.003, subsurf=2)
    gold = bmesh.new()
    point, normal = torso_point(z, 0.0, 0.013)
    buckle(gold, 0.066, 0.050, 0.0055, surface_frame(point, normal))
    return [belt, geo.make_object("R3_BeltBuckle", gold, mats["gold"], matrix, subsurf=2)]


def build_straps(mats, matrix: Matrix):
    """Two leather straps down the chest from under the cape to the belt, with buckles."""
    leather, gold, stitch = bmesh.new(), bmesh.new(), bmesh.new()
    for side in (1, -1):
        zs = [0.384 + i * (0.512 - 0.384) / 8 for i in range(9)]
        rows, centre_line = [], []
        for z in zs:
            lean = (z - 0.384) * 0.10 * side
            x = spec.STRAP_X * side - lean
            rows.append([torso_at_x(x + dx, z, offset=0.004)[0] for dx in (-0.015, 0.0, 0.015)])
            centre_line.append(torso_at_x(x, z, offset=0.0095))
        geo.grid_faces(leather, geo.add_rows(leather, rows), closed_u=False)
        point, normal = centre_line[3]
        buckle(gold, 0.048, 0.040, 0.0044, surface_frame(point + normal * 0.002, normal))
        for dx in (-0.009, 0.009):
            pairs = [torso_at_x(spec.STRAP_X * side - (z - 0.384) * 0.10 * side + dx, z,
                                offset=0.0092) for z in zs]
            geo.dashes(stitch, [p for p, _ in pairs], [n for _, n in pairs], dash=0.005,
                       gap=0.004, width=0.0011)
    return [geo.make_object("R3_ChestStraps", leather, mats["leather_dark"], matrix, solidify=0.005),
            geo.make_object("R3_StrapBuckles", gold, mats["gold"], matrix, subsurf=2),
            geo.make_object("R3_StrapStitch", stitch, mats["thread"], matrix, subsurf=1)]


PACK_HALF = spec.PACK_SIZE[0] * 0.5
PACK_TOP = spec.PACK_C[2] + spec.PACK_SIZE[2] * 0.5
PACK_BACK = spec.PACK_C[1] + spec.PACK_SIZE[1] * 0.5 + 0.009


def cape_edge(angle: float) -> tuple[float, float]:
    degrees = abs((math.degrees(angle) + 180.0) % 360.0 - 180.0)
    reach, height = geo.lerp_table(spec.CAPE_EDGE, degrees)
    return reach, height


def build_cape(mats, matrix: Matrix, lift: float = 0.0):
    """A short shoulder cape: flat round the neck, rolling over the shoulders, with a notch at
    the front and a shallow V at the back. lift raises the front lobes clear of raised arms."""
    bm = bmesh.new()
    lon, rows_n = 48, 7
    rows = []
    edge, edge_normals = [], []
    for j in range(rows_n + 1):
        t = j / rows_n
        row = []
        for i in range(lon):
            a = math.tau * i / lon
            reach, height = cape_edge(a)
            front = max(math.cos(a), 0.0)
            height += lift * front**2 * (0.4 + 0.6 * abs(math.sin(a)))
            out = spec.CAPE_NECK_R + (reach - spec.CAPE_NECK_R) * (0.55 * t + 0.45 * math.sin(t * math.pi / 2))
            drop = (spec.CAPE_NECK_Z - height) * (0.5 * t**1.25 + 0.5 * (1.0 - math.cos(t * math.pi / 2)))
            # A few soft folds: uneven, deeper towards the hem, quiet at the front notch.
            calm = 0.35 + 0.65 * min(abs(math.sin(a * 0.5)) * 1.6, 1.0)
            ripple = t * t * calm * (0.0040 * math.sin(a * 5.0 + 0.6) + 0.0022 * math.sin(a * 11.0 + 1.7))
            drop += t * t * calm * 0.0030 * math.sin(a * 7.0 + 2.1)
            point = Vector((math.sin(a) * (out + ripple), -math.cos(a) * (out + ripple) * 0.98,
                            spec.CAPE_NECK_Z - drop))
            # Over the pack the cloth lies on the flap instead of passing through it.
            over = geo.lerp_table([(0.0, 1.0), (PACK_HALF + 0.012, 1.0), (PACK_HALF + 0.05, 0.0)],
                                  abs(point.x))[0]
            low = geo.lerp_table([(PACK_TOP + 0.014, 1.0), (PACK_TOP + 0.040, 0.0)], point.z)[0]
            if point.y > 0.0:
                point.y = max(point.y, (PACK_BACK + 0.024) * over * low)
            row.append(point)
        rows.append(row)
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=True)
    cape = geo.make_object("R3_Cape", bm, mats["cape"], matrix, solidify=0.0065)
    stitch = bmesh.new()
    for i in range(lon + 1):
        a, b = rows[-2][i % lon], rows[-1][i % lon]
        inner = rows[-3][i % lon]
        tangent = rows[-1][(i + 1) % lon] - rows[-1][i % lon - 1]
        normal = tangent.cross(b - inner).normalized()
        if normal.dot(b - Vector((0, 0, spec.CAPE_NECK_Z - 0.2))) < 0:
            normal = -normal
        edge.append(a.lerp(b, 0.45) + normal * 0.0071)
        edge_normals.append(normal)
    geo.dashes(stitch, edge, edge_normals, dash=0.007, gap=0.006, width=0.0013, lift=0.0, count=84)
    return [cape, geo.make_object("R3_CapeStitch", stitch, mats["thread"], matrix, subsurf=1)]


def build_pack(mats, matrix: Matrix):
    """Leather backpack: body, flap, two straps with buckles, side pouches and stitching."""
    cx, cy, cz = spec.PACK_C
    w, d, h = spec.PACK_SIZE
    body = bmesh.new()
    geo.box(body, (w, d, h), Matrix.Translation((cx, cy, cz)), cuts=2)
    out = [geo.make_object("R3_Pack", body, mats["leather"], matrix, bevel=0.030, subsurf=1)]

    # The flap comes over the top and down the back face to 58% of the height.
    back = cy + d * 0.5
    top = cz + h * 0.5
    edge_z = cz + h * 0.5 - h * 0.60
    profile = [(cy - d * 0.20, top + 0.004), (cy + d * 0.18, top + 0.006),
               (back - 0.010, top - 0.004), (back + 0.005, top - 0.026),
               (back + 0.007, top - 0.055), (back + 0.007, edge_z + 0.020),
               (back + 0.007, edge_z)]
    flap = bmesh.new()
    rows = []
    cols = 9
    for k, (y, z) in enumerate(profile):
        row = []
        last = k == len(profile) - 1
        for c in range(cols):
            u = c / (cols - 1) * 2.0 - 1.0
            half = w * 0.5 + 0.004
            # Rounded lower corners and a gentle curve along the bottom edge.
            sag = -0.010 * (1.0 - u * u) if k >= len(profile) - 2 else 0.0
            tuck = 0.012 * abs(u) ** 4 if last else 0.0
            row.append(Vector((cx + u * half * (1.0 - (0.05 if last else 0.0) * abs(u) ** 3),
                               y, z + sag + tuck)))
        rows.append(row)
    geo.grid_faces(flap, geo.add_rows(flap, rows), closed_u=False)
    out.append(geo.make_object("R3_PackFlap", flap, mats["leather_light"], matrix, solidify=0.009))

    straps, gold, stitch = bmesh.new(), bmesh.new(), bmesh.new()
    for side in (1, -1):
        x = cx + 0.052 * side
        # The straps start under the cape's hem, so nothing pokes through the cloth.
        line = [(back + 0.0100, top - 0.050), (back + 0.0125, top - 0.058),
                (back + 0.0135, top - 0.068), (back + 0.0135, edge_z + 0.010),
                (back + 0.011, edge_z - 0.030), (back + 0.008, edge_z - 0.040)]
        rows = [[Vector((x + dx, y, z)) for dx in (-0.012, 0.0, 0.012)] for y, z in line]
        geo.grid_faces(straps, geo.add_rows(straps, rows), closed_u=False)
        place = Matrix.Translation((x, back + 0.019, edge_z + 0.004)) @ Matrix.Rotation(math.pi, 4, "Z")
        buckle(gold, 0.044, 0.038, 0.0042, place)
    border = [Vector((cx + u * (w * 0.5 - 0.008), back + 0.0165, z))
              for u, z in ((-1, top - 0.050), (-1, edge_z + 0.014), (-0.6, edge_z + 0.004),
                           (0.0, edge_z + 0.0005), (0.6, edge_z + 0.004), (1, edge_z + 0.014),
                           (1, top - 0.050))]
    geo.dashes(stitch, border, [Vector((0, 1, 0))] * len(border), dash=0.006, gap=0.005,
               width=0.0013, lift=0.0)
    for side in (1, -1):
        pouch = bmesh.new()
        geo.box(pouch, (0.030, d * 0.62, h * 0.50),
                Matrix.Translation((cx + (w * 0.5 + 0.006) * side, cy + 0.004, cz - h * 0.14)), cuts=1)
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R3_PackPouch_{tag}", pouch, mats["leather"], matrix,
                                   bevel=0.011, subsurf=1))
    out.append(geo.make_object("R3_PackStraps", straps, mats["leather_dark"], matrix, solidify=0.005))
    out.append(geo.make_object("R3_PackBuckles", gold, mats["gold"], matrix, subsurf=2))
    out.append(geo.make_object("R3_PackStitch", stitch, mats["thread"], matrix, subsurf=1))
    return out
