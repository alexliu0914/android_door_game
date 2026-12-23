"""Head, hair, helmet, stripe and ear cups of the R3 infantry. Built in rest coordinates and
moved by the head frame."""

from __future__ import annotations

import math

import bmesh
import numpy as np
from mathutils import Matrix, Vector

from . import geo, spec
from . import mats as M

LON = 40
# The R4A head (face.Style defaults); the hair follows it.
HEAD_C = (0.0, -0.036, 0.640)
HEAD_R = (0.129, 0.133, 0.110)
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


def _on_head(st, direction: Vector, lift: float = 0.0) -> tuple[Vector, Vector]:
    """The finished head surface in a direction from its centre, and the normal there."""
    from . import face

    p = np.array([tuple(direction)], dtype=np.float64)
    p, _ = face.shape(st, face.on_base(st, p))
    n = face.normal_at(st, p[0])
    return Vector(p[0]) + n * lift, n


# Hairline: from this azimuth (degrees from the front) round the back to the other side.
HAIR_FROM = 98.0
HAIR_LOCKS = 11
# The uniform's collar as the head sees it: middle (behind the head's own middle) and inner radius.
COLLAR_Y, COLLAR_R = 0.038, 0.0655
NECK_R = 0.0575


def _collar_reach(az: float) -> float:
    """Level distance from the head's upright axis to the inside of the collar at an azimuth."""
    b = -math.cos(az) * COLLAR_Y
    return b + math.sqrt(max(b * b - COLLAR_Y**2 + COLLAR_R**2, 0.0))


def _hair_base(st, az: float, z: float) -> tuple[Vector, Vector]:
    """Where the hair lies: on the head down to the nape, then hanging free into the collar. The
    head's underside turns in long before the collar does, which left an open gap there."""
    from . import face

    def on_head(height):
        q = max(1.0 - abs(height / st.radius[2]) ** st.sq_q, 1e-4) ** (1.0 / st.sq_p)
        rim = face.base_point(st, az, math.pi / 2)
        return math.hypot(rim.x, rim.y) * q

    way = Vector((math.sin(az), -math.cos(az), 0.0))
    leave, end = -0.066, -0.106
    reach = on_head(z)
    n = face.normal_at(st, way * reach + Vector((0.0, 0.0, z)))
    goal = max(_collar_reach(az) - 0.0065, on_head(end))
    if z < leave:
        # A cubic from the head's own slope to a slight inward hang at the tips.
        t = (leave - z) / (leave - end)
        a, m = on_head(leave), (on_head(leave - 0.001) - on_head(leave)) * 1000.0 * (leave - end)
        free = ((2 * t**3 - 3 * t**2 + 1) * a + (t**3 - 2 * t**2 + t) * m
                + (3 * t**2 - 2 * t**3) * goal + (t**3 - t**2) * -0.006)
        reach = max(reach, free)
        n = n.lerp(way, _smooth(0.0, 0.6, t)).normalized()
    return way * reach + Vector((0.0, 0.0, z)), n


def build_hair(mats, matrix: Matrix, st=None):
    """A short neat nape under the helmet's rear rim: one soft cap following the head, pressed
    into broad locks that come to rounded points above the collar."""
    from . import face

    st = st or face.Style()
    place = matrix @ Matrix.Translation(st.centre)
    bm = bmesh.new()
    per = 12
    lon, lat = HAIR_LOCKS * per, 16
    rows = []
    span = 360.0 - 2.0 * HAIR_FROM
    for j in range(lat + 1):
        t = j / lat
        row = []
        for i in range(lon + 1):
            u = i / lon
            az = math.radians(HAIR_FROM + span * u)
            lock = u * HAIR_LOCKS
            index, f = int(min(lock, HAIR_LOCKS - 1)), min(lock, HAIR_LOCKS - 1e-6) % 1.0
            # Locks are not all alike: a little longer or shorter, and swept away from the middle.
            vary = math.sin(index * 2.4 + 0.7)
            crown = 1.0 - (2.0 * f - 1.0) ** 2
            side = abs(2.0 * u - 1.0)
            # Lowest at the nape, rising towards the ears where it slips under the ear cup.
            low = -0.1065 + 0.036 * side**8 + 0.0010 * vary - 0.0022 * (crown**0.8 - 0.5)
            top = -0.012
            z = top + (low - top) * t
            sweep = 0.030 * (2.0 * u - 1.0) * t**2
            p, n = _hair_base(st, az + sweep, z)
            # The cap is fullest under the rim and tucks in to the neck at its lower edge.
            full = 0.0050 + 0.0030 * _smooth(0.35, 0.75, t) - 0.0045 * _smooth(0.78, 1.0, t)
            ends = _smooth(0.0, 0.05, u) * _smooth(1.0, 0.95, u)
            groove = 0.0013 * (crown**0.38 - 0.7) * _smooth(0.25, 0.65, t)
            fine = 0.0002 * math.cos(math.tau * lock * 3.0) * _smooth(0.3, 0.6, t)
            row.append(p + n * (full * (0.3 + 0.7 * ends) + groove + fine))
        rows.append(row)
    # The lower edge rolls under and back up to the head.
    under = []
    for p in rows[-1]:
        n = Vector((p.x, p.y, 0.0)).normalized()
        under.append(p - n * 0.0055 + Vector((0.0, 0.0, 0.0012)))
    rows.append(under)
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    hair = geo.make_object("R5_Hair", bm, M.variant(mats, "hair_r5", HAIR, rough=0.50, sheen=0.04), place, subsurf=1)

    # The neck nearly fills the collar, so no view from behind or above falls into a gap beside it.
    neck = bmesh.new()
    geo.loft(neck, [geo.ring((0.0, COLLAR_Y - 0.001, z), (1, 0, 0), (0, 1, 0), 32, r, r)
                    for z, r in ((-0.140, NECK_R - 0.002), (-0.120, NECK_R), (-0.100, NECK_R), (-0.084, NECK_R),
                                 (-0.070, NECK_R - 0.002))])
    return [hair, geo.make_object("R5_Neck", neck, mats["skin"], place, subsurf=1),
            *build_padding(mats, place, st), build_chin_strap(mats, place, st)]


HAIR = "#43261A"
STRAP = "#40261A"


# One line down each side of the face and round under the jaw, as (azimuth from the front in degrees,
# height, half width, height of the roll). The padding is the part beside the cheek, the strap the rest.
PAD_KEYS = ((55.5, 0.0680, 0.0110, 0.0058), (61.8, 0.0480, 0.0140, 0.0070), (66.3, 0.0250, 0.0167, 0.0080),
            (69.1, 0.0020, 0.0185, 0.0084), (71.3, -0.0200, 0.0184, 0.0084), (73.2, -0.0400, 0.0148, 0.0074),
            (74.4, -0.0560, 0.0104, 0.0056), (74.6, -0.0680, 0.0074, 0.0040), (74.0, -0.0780, 0.0054, 0.0028),
            (72.5, -0.0860, 0.0042, 0.0016))
# A slim strap: it leaves the padding behind the cheek and passes under the jaw, not along the front of the chin.
STRAP_KEYS = ((78.0, -0.0300, 0.0062, 0.0028), (77.5, -0.0480, 0.0062, 0.0030), (76.0, -0.0660, 0.0062, 0.0032),
              (72.5, -0.0830, 0.0060, 0.0032), (64.5, -0.0955, 0.0056, 0.0030), (48.0, -0.1045, 0.0050, 0.0026),
              (0.0, -0.1105, 0.0046, 0.0022))


def _face_line(st, keys, count: int) -> list[np.ndarray]:
    """count + 1 smooth samples of the line: x, y, z, half width and height, one array each."""
    from . import face

    rows = []
    for az, z, wide, high in keys:
        q = max(1.0 - abs(z / st.radius[2]) ** st.sq_q, 1e-4) ** (1.0 / st.sq_p)
        p = face.base_point(st, math.radians(abs(az)), math.pi / 2)
        rows.append((math.copysign(p.x, az) * q if az else 0.0, p.y * q, z, wide, high))
    rows = np.array(rows)
    at = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(rows[:, :3], axis=0), axis=1))])
    fine = np.linspace(0.0, at[-1], 401)
    line = np.stack([np.interp(fine, at, rows[:, k]) for k in range(5)], axis=1)
    # Rounded at the keys; the ends are mirrored through themselves, so they stay where they are.
    reach, sigma = 48, 16.0
    weight = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2)
    weight /= weight.sum()
    wide = np.concatenate([2 * line[0] - line[reach:0:-1], line, 2 * line[-1] - line[-2:-reach - 2:-1]])
    line = np.stack([np.convolve(wide[:, k], weight, "valid") for k in range(5)], axis=1)
    pick = np.linspace(0.0, 400.0, count + 1)
    return [np.interp(pick, np.arange(401), line[:, k]) for k in range(5)]


def _face_band(bm, st, line, side: float, ends: tuple[float, float], sink: float = 0.0030) -> None:
    """A soft band lying on the head along a line, its section rounded over and closed underneath.
    ends: the length over which each end rounds off, as a share of the band."""
    xs, ys, zs, wides, highs = line
    path = [Vector((x * side, y, z)) for x, y, z in zip(xs, ys, zs)]
    count = len(path) - 1
    rings = []
    for k, p in enumerate(path):
        tangent = (path[min(k + 1, count)] - path[max(k - 1, 0)]).normalized()
        _, n = _on_head(st, p)
        across = n.cross(tangent).normalized()
        t = k / count
        near = min(t / ends[0] if ends[0] else 1.0, (1.0 - t) / ends[1] if ends[1] else 1.0, 1.0)
        shrink = math.sqrt(max(1.0 - (1.0 - near) ** 2, 0.0)) * 0.92 + 0.08
        ring = []
        for u, v in geo.superellipse(16, 1.0, 1.0, 2.3):
            q, m = _on_head(st, p + across * (u * wides[k] * shrink))
            ring.append(q + m * (v * highs[k] * shrink if v > 0.0 else v * sink))
        rings.append(ring)
    mean = [sum(r, Vector()) / len(r) for r in (rings[0], rings[-1])]
    geo.loft(bm, rings, start=mean[0], end=mean[1])


def build_padding(mats, matrix: Matrix, st) -> list:
    """The dark soft roll between cheek and helmet, from the temple down to the jaw."""
    dark = M.variant(mats, "strap_r5", STRAP, rough=0.5, coat=0.05)
    out = []
    for side in (1, -1):
        bm = bmesh.new()
        _face_band(bm, st, _face_line(st, PAD_KEYS, 40), side, (0.06, 0.10))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        out.append(geo.make_object(f"R5_CheekPad_{'L' if side > 0 else 'R'}", bm, dark, matrix, subsurf=1))
    return out


def build_chin_strap(mats, place: Matrix, st):
    """A slim flat leather strap that comes out from under the padding and runs round the jaw."""
    bm = bmesh.new()
    half = _face_line(st, STRAP_KEYS, 36)
    other = [np.concatenate([(-v if k == 0 else v), v[-2::-1]]) for k, v in enumerate(half)]
    _face_band(bm, st, other, 1.0, (0.03, 0.03))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return geo.make_object("R5_ChinStrap", bm, M.variant(mats, "strap_r5", STRAP, rough=0.5, coat=0.05), place,
                           subsurf=1)


def build_lining(mats, matrix: Matrix, st):
    """Dark padding that closes the gap between the head and the shell just inside the rim."""
    bm = bmesh.new()
    centre = Vector(st.centre)
    lon_n = 96
    rows = [[] for _ in range(5)]
    for i in range(lon_n):
        lon = math.tau * i / lon_n
        shell = helmet_point(lon, rim_theta(lon) - math.radians(3.5), -spec.HELMET_THICK * 0.9)
        skin = _on_head(st, shell - centre)[0] + centre
        # Where the cheek already touches the shell there is nothing to fill.
        if (skin - centre).length > (shell - centre).length - 0.001:
            skin = centre + (shell - centre) * 0.985
        inner = centre + (skin - centre) * 0.96
        down = (helmet_point(lon, rim_theta(lon)) - shell).normalized()
        for row, t, sag in zip(rows, (0.0, 0.2, 0.5, 0.8, 1.0), (0.0, 0.0016, 0.0026, 0.0016, 0.0)):
            row.append(shell.lerp(inner, t) + down * sag)
    geo.grid_faces(bm, geo.add_rows(bm, rows))
    return geo.make_object("R5_HelmetLining", bm, M.variant(mats, "strap_r5", STRAP, rough=0.5, coat=0.05), matrix,
                           subsurf=1)


def helmet_point(lon: float, theta: float, grow: float = 0.0) -> Vector:
    """A point on the helmet shell. lon is from the front towards +X, theta from the top."""
    cx, cy, cz = spec.HELMET_C
    rx, ry, rz = (r + grow for r in spec.HELMET_R)
    # Slightly flatter on top and fuller at the back, as in the side view.
    s = math.sin(theta)
    if theta > math.pi / 2:
        # Below its widest ring the shell drops nearly straight, so it hugs the cheeks; at the back it
        # draws in towards the nape.
        s = 1.0 - (1.0 - s) * (0.42 + 0.18 * _smooth(0.15, 1.0, -math.cos(lon)))
    back = 1.0 + 0.03 * max(math.cos(lon + math.pi), 0.0) * s
    return Vector((cx + rx * s * math.sin(lon), cy - ry * s * math.cos(lon) * back,
                   cz + rz * (math.cos(theta) * 0.985 + 0.015)))


# The helmet's lower edge as (azimuth from the front, angle from the crown) in degrees, one half of it:
# a single arch over the brows that turns down behind the cheeks, passes under the ear cup and rises
# a little to the nape. Smoothed below, so there is no corner anywhere.
RIM_KEYS = ((0.0, 72.7), (10.0, 73.0), (20.0, 74.1), (30.0, 76.3), (40.0, 80.0), (48.0, 84.4), (54.0, 88.6),
            (59.0, 94.0), (62.5, 101.0), (64.5, 110.0), (67.0, 121.0), (71.0, 130.0), (78.0, 135.0), (94.0, 136.6),
            (115.0, 135.6), (145.0, 132.8), (180.0, 131.2))
RIM_COUNT = 192


def _rim_curve() -> tuple[np.ndarray, np.ndarray]:
    """The edge resampled at even steps along its length: azimuth and angle from the crown, starting
    at the front and going round towards +X."""
    keys = np.radians(np.array(RIM_KEYS))
    half = np.concatenate([keys, np.stack([math.tau - keys[-2:0:-1, 0], keys[-2:0:-1, 1]], axis=1)])
    ring = np.concatenate([half, half[:1] + (math.tau, 0.0)])

    def lengths(curve):
        pts = np.array([tuple(helmet_point(a, t)) for a, t in curve])
        return np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])

    for count, sigma in ((960, 14.0), (RIM_COUNT, 0.0)):
        at = lengths(ring)
        u = np.linspace(0.0, at[-1], count + 1)
        ring = np.stack([np.interp(u, at, ring[:, 0]), np.interp(u, at, ring[:, 1])], axis=1)
        if sigma:
            reach = int(sigma * 4)
            weight = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2)
            weight /= weight.sum()
            body = ring[:-1]
            wide = np.concatenate([body[-reach:] - (math.tau, 0.0), body, body[:reach] + (math.tau, 0.0)])
            body = np.stack([np.convolve(wide[:, k], weight, "valid") for k in (0, 1)], axis=1)
            body[:, 0] -= body[0, 0]
            ring = np.concatenate([body, body[:1] + (math.tau, 0.0)])
    return ring[:, 0], ring[:, 1]


RIM_LON, RIM_THETA = _rim_curve()


def rim_theta(lon: float) -> float:
    """How far down the shell reaches at an azimuth."""
    return float(np.interp(lon % math.tau, RIM_LON, RIM_THETA))


def build_helmet(mats, matrix: Matrix):
    bm = bmesh.new()
    lat = 26
    rings = []
    for j in range(1, lat + 1):
        rings.append([helmet_point(a, t * j / lat) for a, t in zip(RIM_LON[:-1], RIM_THETA[:-1])])
    geo.loft(bm, rings, start=helmet_point(0.0, 0.0))
    shell = geo.make_object("R3_Helmet", bm, mats["helmet"], matrix, subsurf=1, solidify=-spec.HELMET_THICK)

    # A soft rolled edge all round, swelling into a padded visor over the face.
    roll = bmesh.new()
    rings = [[rim_point(a, math.tau * k / RIM_N) for k in range(RIM_N)] for a in RIM_LON[:-1]]
    geo.grid_faces(roll, geo.add_rows(roll, rings), closed_u=True, closed_v=True)
    rim = geo.make_object("R3_HelmetRim", roll, mats["helmet_rim"], matrix, subsurf=1)
    return [shell, rim, *build_stripe(mats, matrix), *build_crown_seam(mats, matrix)]


RIM_N = 24
# The roll's section by azimuth, degrees: (azimuth, half depth out of the shell, half height, how far
# its middle stands off the shell, how far that middle is dropped, visor share).
RIM_ROLL = [
    (0.0, 0.0215, 0.0166, 0.0045, 0.0040, 1.0),
    (18.0, 0.0212, 0.0167, 0.0045, 0.0038, 1.0),
    (38.0, 0.0190, 0.0168, 0.0042, 0.0022, 0.8),
    (56.0, 0.0144, 0.0152, 0.0008, 0.0, 0.35),
    (70.0, 0.0110, 0.0124, -0.0040, 0.0, 0.0),
    (100.0, 0.0112, 0.0130, -0.0064, 0.0, 0.0),
    (180.0, 0.0122, 0.0146, -0.0068, 0.0, 0.0),
]


def _folded(lon: float) -> float:
    return abs((lon + math.pi) % math.tau - math.pi)


def _rim_frame(lon: float) -> tuple[Vector, Vector, Vector, float, float]:
    """Middle, outward and upward axes and half sizes of the rolled edge's section."""
    step = 1e-3
    theta = rim_theta(lon)
    rx, ry, off, drop, visor = geo.lerp_table(RIM_ROLL, math.degrees(_folded(lon)))
    here = helmet_point(lon, theta)
    # The edge's own direction, over a stretch long enough to be smooth between samples.
    u = np.interp(lon % math.tau, RIM_LON, np.arange(len(RIM_LON)))
    ends = []
    for du in (-1.5, 1.5):
        at = (u + du) % RIM_COUNT
        k = np.arange(len(RIM_LON))
        ends.append(helmet_point(float(np.interp(at, k, RIM_LON)), float(np.interp(at, k, RIM_THETA))))
    tangent = (ends[1] - ends[0]).normalized()
    normal = (helmet_point(lon + step, theta) - helmet_point(lon - step, theta)).cross(
        helmet_point(lon, theta + step) - helmet_point(lon, theta - step)).normalized()
    if normal.dot(here - Vector(spec.HELMET_C)) < 0.0:
        normal = -normal
    # Over the face the visor points forward and a little down.
    front = Vector((math.sin(lon) * 0.85, -math.cos(lon), -0.62)).normalized()
    outward = normal.lerp(front, visor)
    outward = (outward - tangent * outward.dot(tangent)).normalized()
    up = tangent.cross(outward)
    if up.dot(helmet_point(lon, 0.3) - here) < 0.0:
        up = -up
    return here + outward * off - up * drop, outward, up, rx, ry


def rim_point(lon: float, angle: float, lift: float = 0.0) -> Vector:
    """A point on the rolled edge. angle 0 is straight out of the helmet, a quarter turn is up."""
    middle, outward, up, rx, ry = _rim_frame(lon)
    c, s = math.cos(angle), math.sin(angle)
    e = 2.0 / 2.2
    return middle + outward * ((rx + lift) * math.copysign(abs(c) ** e, c)) + up * (
        (ry + lift) * math.copysign(abs(s) ** e, s))


def _shell_strip(phi: float, x: float, lift: float) -> Vector:
    """A point over the crown, phi from the top (front negative) and x to the side."""
    centre = Vector(spec.HELMET_C)
    rx = spec.HELMET_R[0]
    ratio = math.sqrt(max(1.0 - (x / (rx + lift)) ** 2, 0.0))
    on_meridian = helmet_point(0.0 if phi < 0 else math.pi, abs(phi), lift)
    point = centre + Vector((0.0, (on_meridian.y - centre.y) * ratio, (on_meridian.z - centre.z) * ratio))
    point.x = centre.x + x
    return point


def _stripe_half(phi: float) -> float:
    """Narrower towards the brim and the back rim, like the reference."""
    return spec.STRIPE_HALF * (1.0 - 0.16 * (abs(phi) / math.pi * 1.6) ** 2)


def _across(u: float, lift: float) -> float:
    """Height of the band across its width: flat, rolling down into the shell at the edges."""
    edge = max(abs(u) - 0.86, 0.0) / 0.14
    return lift - (lift + 0.0006) * edge**2


STRIPE_COLS = 13
STRIPE_LIFT = 0.0048


def _stripe_tab(bm, stitch, back: bool) -> None:
    """The piece of the stripe that wraps the rolled edge, from the shell round to its underside."""
    base = math.pi if back else 0.0
    # As wide as the band where they meet, or its corner stands out as a notch.
    half = _stripe_half(rim_theta(base)) + 0.0006
    radius = abs(rim_point(base + 0.2, 0.0).x) / math.sin(0.2)
    first, last = (112.0, -78.0) if back else (128.0, -84.0)
    steps = 26
    rows = []
    for j in range(steps + 1):
        a = math.radians(first + (last - first) * j / steps)
        # The two ends roll into the edge as the sides do.
        end = _across(2.0 * j / steps - 1.0, 0.0034)
        # The corners under the edge are drawn in, so the tab ends round; those at the top slip
        # under the band.
        wide = 1.0 - 0.10 * max((j / steps - 0.80) / 0.20, 0.0) ** 2 - 0.09 * max(1.0 - j / steps / 0.22, 0.0) ** 1.5
        row = []
        for k in range(STRIPE_COLS):
            u = k / (STRIPE_COLS - 1) * 2.0 - 1.0
            lon = math.asin(half * u * wide / radius)
            row.append(rim_point(base - lon if back else lon, a, min(_across(u, 0.0034), end)))
        rows.append(row)
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    for side in (-1, 1):
        lon = math.asin((half - 0.0081) * side / radius)
        lon = base - lon if back else lon
        line = [rim_point(lon, math.radians(a), 0.0030) for a in np.linspace(82.0, -30.0, 12)]
        middle = _rim_frame(lon)[0]
        geo.dashes(stitch, line, [(p - middle).normalized() for p in line], dash=0.0050, gap=0.0045, width=0.0008,
                   lift=0.0)


def build_stripe(mats, matrix: Matrix):
    """An inlaid band from the brim over the top to the back rim: barely proud of the shell, with a
    rounded edge and a fine seam groove along each side, and a tab over the edge at both ends."""
    bm = bmesh.new()
    start = -rim_theta(0.0) + math.radians(0.5)
    end = rim_theta(math.pi) - math.radians(1.0)
    steps = 56
    centre = Vector(spec.HELMET_C)
    rows, seams, lines, normals = [], ([], []), ([], []), []
    for j in range(steps + 1):
        phi = start + (end - start) * j / steps
        width = _stripe_half(phi)
        row = []
        for k in range(STRIPE_COLS):
            u = k / (STRIPE_COLS - 1) * 2.0 - 1.0
            row.append(_shell_strip(phi, width * u, _across(u, STRIPE_LIFT)))
        rows.append(row)
        for side, line, stitches in zip((-1, 1), seams, lines):
            line.append(_shell_strip(phi, side * (width + 0.0012), 0.0002))
            stitches.append(_shell_strip(phi, side * (width - 0.0075), STRIPE_LIFT - 0.0006))
        normals.append((row[STRIPE_COLS // 2] - centre).normalized())
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    stitch = bmesh.new()
    for line in lines:
        # The stitches stop short of the tabs.
        geo.dashes(stitch, line[3:-3], normals[3:-3], dash=0.0062, gap=0.0058, width=0.0008, lift=0.0)
    for back in (False, True):
        _stripe_tab(bm, stitch, back)
    band = geo.make_object("R3_HelmetStripe", bm, mats["stripe"], matrix, subsurf=1)
    groove = bmesh.new()
    for line in seams:
        geo.tube(groove, line, [0.0011] * len(line), n=6, ref=(1.0, 0.0, 0.0))
    seam = geo.make_object("R3_StripeSeam", groove, mats["helmet_seam"], matrix, subsurf=1)
    thread = geo.make_object("R3_StripeStitch", stitch, mats["thread_soft"], matrix, subsurf=1)
    return [band, seam, thread]


def build_crown_seam(mats, matrix: Matrix):
    """One panel seam over the crown from ear to ear, with a fine row of stitches on each side."""
    line_mesh, stitch = bmesh.new(), bmesh.new()
    centre = Vector(spec.HELMET_C)
    top = math.asin((spec.STRIPE_HALF + 0.001) / spec.HELMET_R[0])
    thread = M.variant(mats, "helmet_thread", "#3A5AC8", rough=0.8)
    for side in (1, -1):
        for off, bucket in ((0.0, line_mesh), (0.0052, stitch), (-0.0052, stitch)):
            points = []
            for k in range(25):
                theta = top + (math.radians(88.0) - top) * k / 24
                # A constant distance from the seam, so the rows stay parallel up to the stripe.
                lon = math.pi / 2 + off / (spec.HELMET_R[1] * max(math.sin(theta), 0.2))
                points.append(helmet_point(lon * side, theta, -0.0006 if off == 0.0 else -0.0004))
            if off == 0.0:
                geo.tube(bucket, points, [0.0009] * len(points), n=6, ref=(0.0, 1.0, 0.0))
            else:
                geo.dashes(bucket, points, [(p - centre).normalized() for p in points], dash=0.0052, gap=0.0048,
                           width=0.0007, lift=0.0)
    return [geo.make_object("R5_CrownSeam", line_mesh, mats["helmet_seam"], matrix, subsurf=1),
            geo.make_object("R5_CrownStitch", stitch, thread, matrix, subsurf=1)]


EAR_GOLD = "#F6BF66"
EAR_RING = "#2C3568"
# R5: a little smaller and lower than the R4B cups, and closer to the shell (spec.EAR_*).
EAR_C = (0.158, 0.004, 0.6435)
EAR_R = 0.0715
EAR_GOLD_R = 0.0605
EAR_OUT = 0.2055


def build_ears(mats, matrix: Matrix):
    """Ear cups: a dark satin ring against the shell, then one gently tapering gold cup with soft
    shoulders, a fine groove and a low domed cap."""
    out = []
    ex, ey, ez = EAR_C
    d = EAR_OUT - ex
    r, g = EAR_R, EAR_GOLD_R
    gold = M.variant(mats, "ear_gold", EAR_GOLD, rough=0.40, metal=1.0)
    ring = M.variant(mats, "ear_ring", EAR_RING, rough=0.36, metal=0.45, coat=0.15)
    # (radius, distance out along the ear axis, material of the span that follows)
    # materials: 0 ring, 1 gold, 2 groove.
    profile = [
        (r * 0.84, -0.026, 0), (r * 0.960, -0.014, 0), (r * 0.995, 0.000, 0), (r, d * 0.18, 0),
        (r * 0.990, d * 0.300, 0), (r * 0.955, d * 0.355, 0), (r * 0.905, d * 0.370, 0), (g * 1.030, d * 0.360, 0),
        (g * 1.012, d * 0.340, 1), (g * 1.004, d * 0.370, 1), (g * 0.994, d * 0.440, 1), (g * 0.960, d * 0.580, 1),
        (g * 0.925, d * 0.680, 1), (g * 0.875, d * 0.755, 1), (g * 0.820, d * 0.800, 1), (g * 0.775, d * 0.818, 1),
        (g * 0.748, d * 0.812, 1), (g * 0.736, d * 0.785, 1), (g * 0.731, d * 0.735, 2), (g * 0.709, d * 0.735, 2),
        (g * 0.704, d * 0.795, 1), (g * 0.688, d * 0.848, 1), (g * 0.640, d * 0.892, 1), (g * 0.545, d * 0.932, 1),
        (g * 0.380, d * 0.970, 1), (g * 0.190, d * 0.994, 1), (0.0, d, 1),
    ]
    for side in (1, -1):
        bm = bmesh.new()
        geo.lathe(bm, [(a, b) for a, b, _ in profile], (ex * side, ey, ez), (float(side), 0.0, 0.0),
                  n=40, mats=[m for _, _, m in profile[:-1]])
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R3_Ear_{tag}", bm, [ring, gold, mats["gold_dark"]], matrix, subsurf=2))
    return out
