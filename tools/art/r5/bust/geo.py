"""Mesh primitives for the R3 master model.

Everything is a quad cage that a Subdivision Surface modifier rounds off, so shapes stay editable
in the .blend and the cage vertex order is the same in every pose.
Blender axes: +Z up, the character faces -Y.
"""

from __future__ import annotations

import math

import bmesh
import bpy
from mathutils import Matrix, Vector

TAU = math.tau


def superellipse(n: int, rx: float, ry: float, power: float = 2.0) -> list[tuple[float, float]]:
    """n points of |x/rx|^p + |y/ry|^p = 1, counter-clockwise from +x. power 2 is an ellipse."""
    pts = []
    e = 2.0 / power
    for i in range(n):
        a = TAU * i / n
        c, s = math.cos(a), math.sin(a)
        pts.append((rx * math.copysign(abs(c) ** e, c), ry * math.copysign(abs(s) ** e, s)))
    return pts


def ring(center, u, v, n: int, rx: float, ry: float, power: float = 2.0) -> list[Vector]:
    center, u, v = Vector(center), Vector(u), Vector(v)
    return [center + u * x + v * y for x, y in superellipse(n, rx, ry, power)]


def grid_faces(bm, rows: list[list], closed_u: bool = True, closed_v: bool = False, mat: int = 0):
    """Quads between consecutive rows of BMVerts. closed_u wraps each row around."""
    faces = []
    count = len(rows)
    n = len(rows[0])
    for j in range(count if closed_v else count - 1):
        a, b = rows[j], rows[(j + 1) % count]
        for i in range(n if closed_u else n - 1):
            k = (i + 1) % n
            face = bm.faces.new((a[i], a[k], b[k], b[i]))
            face.material_index = mat
            faces.append(face)
    return faces


def add_rows(bm, rows_of_points) -> list[list]:
    return [[bm.verts.new(p) for p in row] for row in rows_of_points]


def cap(bm, row, tip, flip: bool = False, mat: int = 0) -> None:
    """Closes a ring with a fan to a new vertex at tip."""
    centre = bm.verts.new(tip)
    n = len(row)
    for i in range(n):
        k = (i + 1) % n
        tri = (row[k], row[i], centre) if flip else (row[i], row[k], centre)
        bm.faces.new(tri).material_index = mat


def loft(bm, rings, start=None, end=None, mat: int = 0, mats=None) -> list[list]:
    """A skin over rings of equal point count. start and end are optional pole positions.
    mats gives a material index per span between rings."""
    rows = add_rows(bm, rings)
    for j in range(len(rows) - 1):
        index = mats[j] if mats else mat
        grid_faces(bm, rows[j : j + 2], mat=index)
    if start is not None:
        cap(bm, rows[0], start, flip=True, mat=mats[0] if mats else mat)
    if end is not None:
        cap(bm, rows[-1], end, mat=mats[-1] if mats else mat)
    return rows


def frames(path: list[Vector], ref: Vector) -> list[tuple[Vector, Vector, Vector]]:
    """A (tangent, side, up) frame per path point, kept from twisting by a reference direction."""
    out = []
    count = len(path)
    for i in range(count):
        a = path[max(i - 1, 0)]
        b = path[min(i + 1, count - 1)]
        tangent = (b - a).normalized()
        side = tangent.cross(ref)
        if side.length < 1e-6:
            side = tangent.cross(Vector((1.0, 0.0, 0.0)))
        side.normalize()
        up = side.cross(tangent).normalized()
        out.append((tangent, side, up))
    return out


def tube(bm, path, radii, n: int = 12, ref=(0.0, -1.0, 0.0), power: float = 2.0,
         start_cap: bool = True, end_cap: bool = True, mat: int = 0, mats=None):
    """Sweeps a superellipse along path. radii is one (side, up) pair per path point."""
    path = [Vector(p) for p in path]
    rings = []
    for point, (_, side, up), radius in zip(path, frames(path, Vector(ref)), radii):
        rx, ry = radius if isinstance(radius, tuple) else (radius, radius)
        rings.append(ring(point, side, up, n, rx, ry, power))
    return loft(bm, rings, path[0] if start_cap else None, path[-1] if end_cap else None,
                mat=mat, mats=mats)


def lathe(bm, profile, origin, axis, n: int = 32, mats=None):
    """Revolves (radius, height) pairs about axis through origin. Radius 0 makes a pole."""
    origin, axis = Vector(origin), Vector(axis).normalized()
    helper = Vector((0.0, 0.0, 1.0)) if abs(axis.z) < 0.9 else Vector((1.0, 0.0, 0.0))
    u = axis.cross(helper).normalized()
    v = axis.cross(u).normalized()
    rows = []
    poles = {}
    for index, (radius, height) in enumerate(profile):
        centre = origin + axis * height
        if radius <= 1e-9:
            poles[index] = centre
            rows.append(None)
        else:
            rows.append([bm.verts.new(p) for p in ring(centre, u, v, n, radius, radius)])
    for j in range(len(rows) - 1):
        index = mats[j] if mats else 0
        a, b = rows[j], rows[j + 1]
        if a is None and b is not None:
            cap(bm, b, poles[j], flip=True, mat=index)
        elif b is None and a is not None:
            cap(bm, a, poles[j + 1], mat=index)
        elif a is not None:
            grid_faces(bm, [a, b], mat=index)
    return rows


def box(bm, size, matrix: Matrix | None = None, mat: int = 0, cuts: int = 0):
    """A box of the given full size. cuts adds loops so a subdivided box keeps flatter sides."""
    n = cuts + 1
    place = (matrix or Matrix()) @ Matrix.Diagonal((*size, 1.0))
    verts = {}

    def vert(i: int, j: int, k: int):
        key = (i, j, k)
        if key not in verts:
            verts[key] = bm.verts.new(place @ Vector((i / n - 0.5, j / n - 0.5, k / n - 0.5)))
        return verts[key]

    for axis in range(3):
        for end in (0, n):
            for a in range(n):
                for b in range(n):
                    corners = []
                    for da, db in ((0, 0), (1, 0), (1, 1), (0, 1)):
                        index = [0, 0, 0]
                        index[axis] = end
                        index[(axis + 1) % 3] = a + da
                        index[(axis + 2) % 3] = b + db
                        corners.append(vert(*index))
                    if end == 0:
                        corners.reverse()
                    bm.faces.new(corners).material_index = mat
    return list(verts.values())


def dashes(bm, points, normals, dash: float = 0.007, gap: float = 0.005, width: float = 0.0016,
           lift: float = 0.0006, mat: int = 0, count: int = 0) -> None:
    """Stitching: small raised lozenges along a polyline lying on a surface. count fixes the
    number of stitches, for a line whose length changes with the pose."""
    points = [Vector(p) for p in points]
    lengths = [(b - a).length for a, b in zip(points, points[1:])]
    total = sum(lengths)
    if count:
        period = total / count
        dash = period * dash / (dash + gap)
    else:
        period = dash + gap
        count = int((total - dash) / period + 1e-6) + 1
    segment, start = 0, 0.0
    for k in range(count):
        at = k * period + dash * 0.5
        while segment < len(lengths) - 1 and at > start + lengths[segment]:
            start += lengths[segment]
            segment += 1
        a, b = points[segment], points[segment + 1]
        direction = (b - a).normalized()
        normal = (Vector(normals[segment]) + Vector(normals[segment + 1])).normalized()
        centre = a + direction * (at - start) + normal * lift
        side = direction.cross(normal).normalized()
        basis = Matrix((direction, side, normal)).transposed().to_4x4()
        basis.translation = centre
        made = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
        bmesh.ops.transform(bm, matrix=basis @ Matrix.Diagonal((dash * 0.5, width, width, 1.0)),
                            verts=made["verts"])
        for face in {f for v in made["verts"] for f in v.link_faces}:
            face.material_index = mat


def bezier(a, b, c, steps: int) -> list[Vector]:
    """Quadratic curve from a to c pulled towards b, without the end points."""
    a, b, c = Vector(a), Vector(b), Vector(c)
    out = []
    for i in range(1, steps):
        t = i / steps
        out.append(a * (1 - t) ** 2 + b * 2 * t * (1 - t) + c * t * t)
    return out


def lerp_table(table: list[tuple], x: float) -> tuple:
    """Linear lookup in rows of (key, value...), clamped at both ends, eased between rows."""
    if x <= table[0][0]:
        return table[0][1:]
    for lo, hi in zip(table, table[1:]):
        if x <= hi[0]:
            t = (x - lo[0]) / (hi[0] - lo[0])
            t = t * t * (3.0 - 2.0 * t)
            return tuple(a + (b - a) * t for a, b in zip(lo[1:], hi[1:]))
    return table[-1][1:]


def make_object(name: str, bm, materials, matrix: Matrix | None = None, subsurf: int = 2,
                solidify: float = 0.0, bevel: float = 0.0, bevel_segments: int = 3,
                collection=None, crease: float = 0.0) -> bpy.types.Object:
    """Turns the bmesh into an object with its modifier stack: solidify, bevel, subdivision."""
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    for material in materials if isinstance(materials, (list, tuple)) else [materials]:
        mesh.materials.append(material)
    mesh.shade_smooth()
    obj = bpy.data.objects.new(name, mesh)
    (collection or bpy.context.scene.collection).objects.link(obj)
    if matrix is not None:
        obj.matrix_world = matrix
    if solidify:
        mod = obj.modifiers.new("Solidify", "SOLIDIFY")
        mod.thickness = abs(solidify)
        mod.offset = 1.0 if solidify > 0 else -1.0
        mod.use_even_offset = True
    if bevel:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = bevel_segments
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(40.0)
        mod.harden_normals = False
    if subsurf:
        mod = obj.modifiers.new("Subdivision", "SUBSURF")
        mod.levels = subsurf
        mod.render_levels = subsurf
    return obj
