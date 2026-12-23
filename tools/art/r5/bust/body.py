"""Torso, limbs, hands and boots of the R3 infantry."""

from __future__ import annotations

import math

import bmesh
from mathutils import Matrix, Vector

from . import geo, spec
from .rig import Rig, frame_from

N_BODY = 20


def torso_section(z: float) -> tuple[float, float, float, float]:
    return geo.lerp_table(spec.TORSO, z)


def torso_point(z: float, angle: float, offset: float = 0.0) -> tuple[Vector, Vector]:
    """A point on the torso and its outward normal. angle is from the front, towards +X."""
    cy, rx, ry, power = torso_section(z)
    e = 2.0 / power
    c, s = math.cos(angle), math.sin(angle)
    x = rx * math.copysign(abs(s) ** e, s)
    y = -ry * math.copysign(abs(c) ** e, c)
    normal = Vector((math.copysign(abs(s) ** (2 - e), s) / rx,
                     -math.copysign(abs(c) ** (2 - e), c) / ry, 0.0)).normalized()
    return Vector((x, cy + y, z)) + normal * offset, normal


def torso_at_x(x: float, z: float, back: bool = False, offset: float = 0.0) -> tuple[Vector, Vector]:
    """The torso surface point with the given x, on the front or the back."""
    _, rx, _, power = torso_section(z)
    ratio = min(abs(x) / rx, 0.999)
    cos_part = (1.0 - ratio**power) ** (1.0 / power)
    angle = math.atan2(math.copysign(ratio ** (power / 2), x), cos_part ** (power / 2))
    if back:
        angle = math.pi - angle
    return torso_point(z, angle, offset)


def torso_ring(z: float, offset: float = 0.0, n: int = N_BODY) -> list[Vector]:
    return [torso_point(z, math.tau * i / n, offset)[0] for i in range(n)]


def build_torso(mats, matrix: Matrix):
    bm = bmesh.new()
    rings = [torso_ring(row[0]) for row in spec.TORSO]
    geo.loft(bm, rings, start=(0.0, 0.004, spec.TORSO_BOTTOM_Z), end=(0.0, 0.0, 0.566))
    return geo.make_object("R3_Torso", bm, mats["uniform"], matrix)


def build_collar(mats, matrix: Matrix):
    bm = bmesh.new()
    profile = [(0.047, 0.538), (0.060, 0.538), (0.064, 0.552), (0.062, 0.570), (0.053, 0.574),
               (0.049, 0.560)]
    geo.lathe(bm, profile, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), n=20)
    return geo.make_object("R3_Collar", bm, mats["uniform"], matrix)


def build_seam(mats, matrix: Matrix):
    """The raised front placket with a row of stitches each side, and the collar button."""
    bm = bmesh.new()
    rows = []
    zs = [0.300 + i * (0.532 - 0.300) / 11 for i in range(12)]
    for z in zs:
        rows.append([torso_at_x(x, z, offset=0.0012)[0] for x in (-0.009, 0.0, 0.009)])
    geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)
    obj = geo.make_object("R3_Placket", bm, mats["uniform"], matrix, solidify=0.004)
    stitch = bmesh.new()
    for x in (-0.016, 0.016):
        pairs = [torso_at_x(x, z, offset=0.0004) for z in zs]
        geo.dashes(stitch, [p for p, _ in pairs], [n for _, n in pairs])
    threads = geo.make_object("R3_PlacketStitch", stitch, mats["thread_blue"], matrix, subsurf=1)
    # The clasp at the collar: a gold dome with a stepped rim on a round blue tab.
    point, normal = torso_at_x(0.0, 0.5265, offset=0.0035)
    normal = (normal + Vector((0.0, 0.0, 0.25))).normalized()
    tab = bmesh.new()
    geo.lathe(tab, [(0.0, 0.0045), (0.016, 0.0042), (0.0195, 0.002), (0.020, -0.003), (0.0, -0.004)],
              point, normal, n=24)
    button = bmesh.new()
    geo.lathe(button, [(0.0, 0.0125), (0.006, 0.0115), (0.0105, 0.0085), (0.0122, 0.0058),
                       (0.0128, 0.0052), (0.0140, 0.0048), (0.0142, 0.0036), (0.0, 0.0030)],
              point, normal, n=24)
    return [obj, threads, geo.make_object("R4B_ClaspTab", tab, mats["uniform"], matrix),
            geo.make_object("R3_CollarButton", button, mats["gold"], matrix)]


def _limb_path(a: Vector, mid: Vector, c: Vector, steps: int = 4) -> list[Vector]:
    p0 = a.lerp(mid, 0.55)
    p1 = mid.lerp(c, 0.45)
    return [a, a.lerp(mid, 0.3), p0, *geo.bezier(p0, mid, p1, steps), p1, mid.lerp(c, 0.75), c]


def build_arm(rig: Rig, side: int, mats):
    """Sleeve, glove cuff and mitten of one arm."""
    shoulder, elbow, wrist, hand = rig.arms[side]
    r = spec.ARM_R
    path = _limb_path(shoulder, elbow, wrist)
    count = len(path)
    radii = []
    for i in range(count):
        t = i / (count - 1)
        # A puffy sleeve: full at the upper arm, a little fuller before the cuff.
        radii.append(r * (0.94 + 0.10 * math.sin(math.pi * min(t * 1.15, 1.0)) + 0.05 * t))
    bm = bmesh.new()
    ref = (wrist - shoulder).cross(elbow - shoulder)
    ref = ref.normalized() if ref.length > 1e-5 else Vector((0.0, -1.0, 0.0))
    geo.tube(bm, path, radii, n=12, ref=ref)
    tag = "L" if side > 0 else "R"
    sleeve = geo.make_object(f"R3_Sleeve_{tag}", bm, mats["uniform"])

    axis = (wrist - elbow).normalized()
    frame = frame_from(wrist, axis, hand.col[2].to_3d())
    cuff = bmesh.new()
    profile = [(0.034, -0.026), (0.050, -0.025), (0.056, -0.010), (0.056, 0.008), (0.050, 0.020),
               (0.034, 0.021)]
    geo.lathe(cuff, profile, (0, 0, 0), (0, 0, 1), n=16)
    cuff_obj = geo.make_object(f"R3_GloveCuff_{tag}", cuff, mats["glove"], frame)
    curl = rig.pose.curl_l if side > 0 else rig.pose.curl_r
    return [sleeve, cuff_obj, build_hand(side, curl, mats, hand, tag)]


def build_hand(side: int, curl: float, mats, matrix: Matrix, tag: str):
    """A mitten: fingers along +X, palm towards -Z, thumb on the body's forward side."""
    bm = bmesh.new()
    length = spec.HAND_LEN
    stations = 7
    point = Vector((0.0, 0.0, 0.0))
    direction = Vector((1.0, 0.0, 0.0))
    path, radii = [], []
    widths = [0.034, 0.043, 0.047, 0.046, 0.042, 0.034, 0.020]
    thick = [0.030, 0.033, 0.033, 0.031, 0.029, 0.025, 0.016]
    for i in range(stations):
        path.append(point.copy())
        radii.append((widths[i], thick[i]))
        if i >= 2:
            bend = curl / (stations - 3)
            direction = Matrix.Rotation(bend, 3, "Y") @ direction
        point = point + direction * (length / (stations - 1))
    rings = []
    for p, (w, t), (tangent, _, _) in zip(path, radii, geo.frames(path, Vector((0, 1, 0)))):
        up = Vector((0.0, 1.0, 0.0)).cross(tangent).normalized()
        rings.append(geo.ring(p, Vector((0, 1, 0)), up, 12, w, t, 2.3))
    geo.loft(bm, rings, start=path[0] - Vector((0.012, 0, 0)), end=path[-1] + direction * 0.008)
    thumb_y = -float(side)
    base = Vector((0.022, thumb_y * 0.032, -0.004))
    tip = base + Vector((0.034, thumb_y * 0.030, -0.012 - 0.024 * min(curl, 1.2)))
    geo.tube(bm, [base, base.lerp(tip, 0.5), tip], [0.019, 0.018, 0.014], n=8,
             ref=(0.0, 0.0, 1.0))
    return geo.make_object(f"R3_Hand_{tag}", bm, mats["glove"], matrix)


def build_leg(rig: Rig, side: int, mats):
    """Trouser leg with its folds, the cream cuff and the thigh pocket."""
    hip, knee, ankle, _ = rig.legs[side]
    tag = "L" if side > 0 else "R"
    r = spec.LEG_R
    top = hip + (rig.torso.to_3x3() @ Vector((0.0, 0.0, 0.02)))
    hem = knee.lerp(ankle, 0.62)
    path = [top, hip, hip.lerp(knee, 0.5), *geo.bezier(hip.lerp(knee, 0.5), knee,
            knee.lerp(hem, 0.5), 3), knee.lerp(hem, 0.5), knee.lerp(hem, 0.8), hem,
            hem.lerp(ankle, 0.5), ankle]
    # Wide thigh, a soft fold at the knee, a blouse over the cuff, then tucked in.
    scale = [0.96, 1.04, 1.07, 1.04, 0.97, 1.03, 0.955, 1.05, 1.02, 0.86, 0.74]
    depth = [1.02, 1.08, 1.11, 1.08, 1.01, 1.07, 0.99, 1.08, 1.04, 0.88, 0.76]
    radii = [(r * s, r * d) for s, d in zip(scale, depth)]
    bm = bmesh.new()
    geo.tube(bm, path, radii, n=14, ref=rig.torso.to_3x3() @ Vector((0.0, 0.0, 1.0)), power=2.2)
    leg = geo.make_object(f"R3_Trouser_{tag}", bm, mats["uniform"])

    axis = (knee - ankle).normalized()
    frame = frame_from(ankle, axis, rig.torso.col[0].to_3d())
    cuff = bmesh.new()
    c = spec.CUFF_R
    profile = [(c - 0.016, -0.012), (c - 0.002, -0.011), (c + 0.002, 0.0), (c + 0.002, 0.020),
               (c - 0.003, 0.032), (c - 0.016, 0.033)]
    geo.lathe(cuff, profile, (0, 0, 0), (0, 0, 1), n=18)
    cuff_obj = geo.make_object(f"R3_LegCuff_{tag}", cuff, mats["cream"], frame)

    thigh = frame_from(hip, (hip - knee).normalized(), rig.torso.col[0].to_3d())
    return [leg, cuff_obj, *build_pocket(side, mats, thigh, tag)]


def build_pocket(side: int, mats, thigh: Matrix, tag: str):
    """Cargo pocket on the outer thigh, in the thigh frame (origin at the hip, +Z up the leg)."""
    turn = math.radians(46.0) * side
    normal = Vector((math.sin(turn), -math.cos(turn), 0.0))
    across = Vector((math.cos(turn), math.sin(turn), 0.0))
    centre = normal * (spec.LEG_R * 1.0) + Vector((0.0, 0.0, -0.050))
    place = (thigh @ Matrix.Translation(centre)
             @ Matrix((across, normal, Vector((0, 0, 1)))).transposed().to_4x4())
    bm = bmesh.new()
    geo.box(bm, (0.078, 0.030, 0.082), Matrix.Translation((0.0, 0.0, -0.006)), cuts=1)
    body = geo.make_object(f"R3_Pocket_{tag}", bm, mats["uniform"], place, bevel=0.009, subsurf=1)
    flap = bmesh.new()
    geo.box(flap, (0.084, 0.013, 0.034), Matrix.Translation((0.0, 0.0125, 0.022)), cuts=1)
    flap_obj = geo.make_object(f"R3_PocketFlap_{tag}", flap, mats["uniform"], place, bevel=0.005,
                               subsurf=1)
    button = bmesh.new()
    geo.lathe(button, [(0.0, 0.0275), (0.007, 0.026), (0.0092, 0.022), (0.0088, 0.018)],
              (0.0, 0.0, 0.020), (0.0, 1.0, 0.0), n=10)
    stitch = bmesh.new()
    loop = [Vector((x, 0.0188, z)) for x, z in ((-0.031, 0.031), (-0.031, 0.012), (0.031, 0.012),
                                                 (0.031, 0.031))]
    geo.dashes(stitch, loop, [Vector((0, 1, 0))] * 4, dash=0.005, gap=0.004, width=0.0012)
    return [body, flap_obj, geo.make_object(f"R3_PocketButton_{tag}", button, mats["gold"], place),
            geo.make_object(f"R3_PocketStitch_{tag}", stitch, mats["thread_blue"], place, subsurf=1)]


def _footprint(length: float, half_width: float, heel: float, n: int, z: float,
               toe_power: float = 2.4) -> list[Vector]:
    """A boot outline at height z: round heel at +Y, wider rounded toe at -Y."""
    pts = []
    centre_y = heel - length * 0.5
    for x, y in geo.superellipse(n, half_width, length * 0.5, toe_power):
        widen = 1.0 + 0.17 * max(-y / (length * 0.5), 0.0) - 0.12 * max(y / (length * 0.5), 0.0)
        pts.append(Vector((x * widen, centre_y + y, z)))
    return pts


def build_boot(rig: Rig, side: int, mats):
    """Boot, sole with tread lugs and rivets, in the foot frame (origin at the ankle)."""
    matrix = rig.legs[side][3]
    tag = "L" if side > 0 else "R"
    ground = -spec.ANKLE_Z
    heel = 0.070
    n = 16
    shaft = spec.LEG_R - 0.008
    # (height above the ground, length, half width, heel position)
    sections = [
        (spec.SOLE_H - 0.006, spec.BOOT_LEN - 0.006, spec.BOOT_W - 0.002, heel - 0.002),
        (0.054, spec.BOOT_LEN - 0.004, spec.BOOT_W, heel - 0.001),
        (0.080, spec.BOOT_LEN - 0.014, spec.BOOT_W - 0.003, heel - 0.003),
        (0.103, spec.BOOT_LEN - 0.056, spec.BOOT_W - 0.010, heel - 0.006),
        (0.118, 0.142, shaft + 0.002, heel - 0.008),
        (0.140, 0.126, shaft, heel - 0.009),
        (0.166, 0.122, shaft - 0.001, heel - 0.010),
    ]
    bm = bmesh.new()
    rings = [_footprint(length, w, h, n, ground + z) for z, length, w, h in sections]
    top = sections[-1]
    geo.loft(bm, rings, start=(0.0, heel - spec.BOOT_LEN * 0.5, ground + 0.02),
             end=(0.0, top[3] - top[1] * 0.5, ground + top[0] + 0.004))
    boot = geo.make_object(f"R3_Boot_{tag}", bm, mats["boot"], matrix)

    sole = bmesh.new()
    lower = _footprint(spec.BOOT_LEN + 0.004, spec.BOOT_W + 0.003, heel + 0.002, n, ground + 0.011)
    upper = _footprint(spec.BOOT_LEN + 0.004, spec.BOOT_W + 0.003, heel + 0.002, n,
                       ground + spec.SOLE_H)
    geo.loft(sole, [lower, upper], start=(0.0, heel - spec.BOOT_LEN * 0.5, ground + 0.011),
             end=(0.0, heel - spec.BOOT_LEN * 0.5, ground + spec.SOLE_H))
    sole_obj = geo.make_object(f"R3_Sole_{tag}", sole, mats["sole"], matrix, bevel=0.005, subsurf=2)

    lugs = bmesh.new()
    count = 6
    for i in range(count):
        y = heel - 0.016 - (spec.BOOT_LEN - 0.030) * i / (count - 1)
        along = abs((i / (count - 1)) * 2.0 - 1.0)
        width = (spec.BOOT_W + 0.001) * 2.0 * (1.0 - 0.22 * along**2.4) * (0.94 + 0.08 * (i / count))
        geo.box(lugs, (width, 0.022, 0.016), Matrix.Translation((0.0, y, ground + 0.008)))
    lug_obj = geo.make_object(f"R3_SoleLugs_{tag}", lugs, mats["sole"], matrix, bevel=0.004,
                              subsurf=1)

    rivets = bmesh.new()
    for x in (-0.030, 0.030):
        origin = Vector((x, top[3] - top[1] + 0.012 + abs(x) * 0.25, ground + 0.128))
        geo.lathe(rivets, [(0.0, 0.004), (0.0050, 0.003), (0.0064, 0.0), (0.006, -0.003)], origin,
                  Vector((x * 6.0, -1.0, 0.25)), n=10)
    rivet_obj = geo.make_object(f"R3_BootRivets_{tag}", rivets, mats["gold"], matrix)
    return [boot, sole_obj, lug_obj, rivet_obj]
