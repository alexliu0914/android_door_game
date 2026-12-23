"""R5 backpack, chest straps, belt and buckles, in torso rest coordinates.

Every leather piece is an "onion" panel: a rounded rectangle drawn as nested outlines, where a
profile gives the height at each distance from the edge (rolled edge, welt, stitch channel, field).
The flat panel is then laid on a surface (the pack's back face, a side, the chest, a strap path).
The profile also writes a "seam" weight that darkens the leather in its creases.
"""
from __future__ import annotations

import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from bust import geo, spec
from bust import mats as M
from bust.body import torso_at_x, torso_point

# --- measurements ----------------------------------------------------------------------------
Z0, Z1 = 0.305, 0.4685  # pack body, bottom and top; the flap adds its thickness on top
Y_IN = 0.050  # face against the wearer's back
HALF_LOW, HALF_TOP = 0.1085, 0.1010
EDGE_R = 0.0150  # rounding between the back face and the gusset
FLAP_Z, FLAP_T = 0.3905, 0.0062
STRAP_X, BUCKLE_Z = 0.0520, 0.3880
BUCKLE_YAW = 6.0  # the pack buckles turn outwards a little: their outer side rests on the flap
CHEST_BUCKLE_Z = 0.418
SLIDE = 0.0215  # how far down its strap a raised sleeve can push a chest buckle
BELT_Z, BELT_H = 0.350, 0.0335

WORN = 0.42  # crease weight on the rubbed outer edges
STITCH = dict(dash=0.0052, gap=0.0034, width=0.00095)


def ease(t: float) -> float:
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def pack_half(z: float) -> float:
    return HALF_LOW + (HALF_TOP - HALF_LOW) * ease((z - 0.37) / 0.11)


def pack_back(z: float) -> float:
    """y of the pack's back face: a wedge, thinner at the top, rolling in towards the bottom."""
    low = min(max(1.0 - (z - Z0) / 0.040, 0.0), 1.0)
    return 0.1385 - 0.0300 * ease((z - 0.345) / 0.15) - 0.0095 * low * low


# --- panels ----------------------------------------------------------------------------------
def outline(hw, hh, r, ne=(8, 8), nc=6):
    """A rounded rectangle, counter-clockwise from the right edge's upper end. ne: segments along
    the horizontal and the vertical edges."""
    r = min(r, hw, hh)
    pts = []
    corners = ((hw - r, hh - r, 0.0), (r - hw, hh - r, 90.0), (r - hw, r - hh, 180.0), (hw - r, r - hh, 270.0))
    for i, (cx, cy, start) in enumerate(corners):
        arc = []
        for k in range(nc + 1):
            a = math.radians(start + 90.0 * k / nc)
            arc.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        pts += arc
        nx, ny, begin = corners[(i + 1) % 4]
        a = math.radians(begin)
        nxt = (nx + r * math.cos(a), ny + r * math.sin(a))
        steps = ne[0] if i in (0, 2) else ne[1]
        for k in range(1, steps):
            t = k / steps
            pts.append((arc[-1][0] + (nxt[0] - arc[-1][0]) * t, arc[-1][1] + (nxt[1] - arc[-1][1]) * t))
    return pts


def lifted(base, sign: float = 1.0):
    """place(a, b, h): the surface point base(a, b) raised by h along the surface normal."""
    e = 2e-4

    def place(a, b, h):
        n = (base(a + e, b) - base(a - e, b)).cross(base(a, b + e) - base(a, b - e)).normalized() * sign
        return base(a, b) + n * h

    return place


def seam_layer(bm):
    return bm.verts.layers.float.get("seam") or bm.verts.layers.float.new("seam")


def close_under(bm, ring: list) -> None:
    """Zips the hidden underside shut with quads: one n-gon of 180 sides made subdivision take 30 s."""
    n = len(ring)
    for i in range((n - 1) // 2):
        quad = [ring[i], ring[n - 1 - i], ring[n - 2 - i], ring[i + 1]]
        bm.faces.new(quad if quad[2] is not quad[3] else quad[:3])


def panel(bm, hw, hh, r, profile, place, ne=(8, 8), nc=6, r_min=None, shade=None):
    """profile: (inset, height, seam) from the underside round the edge to the field. shade(b) adds
    to the seam weight along the panel, for the leather that lies under a buckle's bars."""
    layer = seam_layer(bm)
    r_min = r * 0.35 if r_min is None else r_min
    small = min(hw, hh)
    last = profile[-1]
    rows = list(profile)
    for t in (0.35, 0.68, 1.0):  # the plain field, closed on its own spine
        rows.append((last[0] + (small - last[0]) * t, last[1], last[2]))
    made, first = [], None
    for inset, h, seam in rows:
        if small - inset < 1e-6:
            pts = outline(hw - small, hh - small, 0.0, ne, nc)
        else:
            pts = outline(hw - inset, hh - inset, max(r - max(inset, 0.0), min(r_min, small - inset)), ne, nc)
        row = []
        for a, b in pts:
            v = bm.verts.new(place(a, b, h))
            v[layer] = max(seam, shade(b)) if shade else seam
            row.append(v)
        made.append(row)
    first = made[0]
    for a, b in zip(made, made[1:]):
        geo.grid_faces(bm, [a, b])
    close_under(bm, first)
    bmesh.ops.remove_doubles(bm, verts=[v for v in made[-1]], dist=1e-6)
    return made


def bar_shade(centre: float, reach: float, soft: float = 0.0042):
    """Seam weight either side of a buckle's centre, where its two bars press on the strap."""
    return lambda b: 0.62 * math.exp(-(((abs(b - centre) - reach) / soft) ** 2))


def edge_profile(t: float, base: float = -0.0012, roll: float | None = None, welt: float = 0.0, stitch_at: float = 0.0,
                 crown: float = 0.0, steps: int = 4):
    """Thick leather of height t: a rolled edge, then (optional) a groove inside a welt of the given
    width, then a shallow channel at stitch_at for the thread."""
    roll = min(t * 0.55, 0.0028) if roll is None else roll
    out = [(roll * 0.9, base, 1.0), (roll * 0.15, base, 0.9), (0.0, base + (t - roll - base) * 0.45, 0.55)]
    for k in range(steps + 1):
        a = math.pi / 2 * k / steps
        # The rubbed edge is darker than the field, fading out over the top of the roll.
        out.append((roll * (1 - math.cos(a)), t - roll * (1 - math.sin(a)), WORN * (1.0 - 0.75 * k / steps)))
    if welt:
        out += [(welt * 0.80, t - 0.0001, 0.05), (welt - 0.0003, t - 0.0010, 0.8), (welt + 0.0006, t - 0.0020, 1.0),
                (welt + 0.0015, t - 0.0016, 0.85), (welt + 0.0027, t - 0.0007, 0.18)]
        t -= 0.0007
    if stitch_at:
        w = 0.0019
        out += [(stitch_at - w, t, 0.05), (stitch_at - w * 0.35, t - 0.0005, 0.6),
                (stitch_at + w * 0.35, t - 0.0005, 0.6), (stitch_at + w, t, 0.05)]
        out.append((stitch_at + w * 2.4, t + crown * 0.5, 0.0))
    out.append((out[-1][0] + 0.004, t + crown, 0.0))
    # On a narrow strap the stitches start before the rolled edge ends: never step back outwards.
    for k in range(3, len(out)):
        out[k] = (max(out[k][0], out[k - 1][0] + 0.00025), *out[k][1:])
    return out


def stitches(bm, pts2d, h, place, closed=False, dash=0.0052, gap=0.0034, width=0.00095, count=0):
    """Little capsules of thread along a path drawn in the panel's own flat coordinates. count fixes
    their number where the path's length changes with the pose."""
    e = 1e-3
    line = []
    if closed:
        pts2d = list(pts2d) + [pts2d[0]]
    for (ax, ay), (bx, by) in zip(pts2d, pts2d[1:]):
        n = max(int(math.hypot(bx - ax, by - ay) / 0.0015), 1)
        line += [(ax + (bx - ax) * k / n, ay + (by - ay) * k / n) for k in range(n)]
    line.append(tuple(pts2d[-1]))
    pos = [place(a, b, h) for a, b in line]
    nor = [(place(a, b, h + e) - p).normalized() for (a, b), p in zip(line, pos)]
    cum = [0.0]
    for a, b in zip(pos, pos[1:]):
        cum.append(cum[-1] + (b - a).length)
    count = count or max(int(round(cum[-1] / (dash + gap))), 1)
    period = cum[-1] / count
    dash = period * dash / (dash + gap)

    def at(s):
        lo = 0
        hi = len(cum) - 1
        while hi - lo > 1:
            mid = (lo + hi) // 2
            lo, hi = (mid, hi) if cum[mid] <= s else (lo, mid)
        t = (s - cum[lo]) / max(cum[hi] - cum[lo], 1e-9)
        return pos[lo].lerp(pos[hi], t), nor[lo].lerp(nor[hi], t).normalized()

    # Sewn, not printed: every stitch differs a little in length, place, slant and thickness.
    chance = random.Random(count)
    for k in range(count):
        long = dash * chance.uniform(0.80, 1.10)
        mid = (k + 0.5) * period + chance.uniform(-0.07, 0.07) * period
        a, b = max(mid - long / 2, 0.0), min(mid + long / 2, cum[-1])
        slant, wide = chance.uniform(-0.30, 0.30) * width, chance.uniform(0.86, 1.10)
        rings = []
        ends = (at(a), at(b))
        axis = (ends[1][0] - ends[0][0]).normalized()
        for t, rad, sink in ((0.06, 0.62, 0.30), (0.22, 1.0, 0.0), (0.5, 1.08, -0.12), (0.78, 1.0, 0.0), (0.94, 0.62, 0.30)):
            p, n = at(a + (b - a) * t)
            side = axis.cross(n).normalized()
            p = p + side * slant * (2.0 * t - 1.0)
            up = side.cross(axis).normalized()
            rings.append(geo.ring(p - n * width * sink, side, up, 6, width * wide * rad, width * wide * rad * 0.85))
        geo.loft(bm, rings, start=ends[0][0] - ends[0][1] * width * 0.4, end=ends[1][0] - ends[1][1] * width * 0.4)


# --- surfaces --------------------------------------------------------------------------------
def back_surface(u: float, v: float) -> Vector:
    """The pack's skin seen from behind, unrolled: u across (wraps round the edge to the gusset),
    v is z up to the top edge and then runs forward over the top."""
    zc = Z1 - EDGE_R
    if v <= zc:
        z, dy = v, 0.0
    else:
        a = (v - zc) / EDGE_R
        if a <= math.pi / 2:
            z, dy = zc + EDGE_R * math.sin(a), EDGE_R * (1 - math.cos(a))
        else:
            z, dy = Z1, EDGE_R + (a - math.pi / 2) * EDGE_R
    flat = pack_half(z) - EDGE_R
    s = abs(u) - flat
    if s <= 0.0:
        x, dx = abs(u), 0.0
    else:
        a = min(s / EDGE_R, math.pi / 2)
        x, dx = flat + EDGE_R * math.sin(a), EDGE_R * (1 - math.cos(a)) + max(s - EDGE_R * math.pi / 2, 0.0)
    return Vector((math.copysign(x, u), pack_back(z) - dx - dy, z))


def strip_surface(x0: float, path):
    """A strap hanging in the YZ plane at x0; path gives (y, z) by arc length from its top end."""
    pts = [Vector((0.0, y, z)) for y, z in path]
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + (b - a).length)

    def base(a, s):
        s = -s
        k = 0
        while k < len(cum) - 2 and cum[k + 1] < s:
            k += 1
        t = (s - cum[k]) / (cum[k + 1] - cum[k])
        p = pts[k] + (pts[k + 1] - pts[k]) * t
        return Vector((x0 - a, p.y, p.z))

    return base, cum[-1]


def smooth(points, steps: int = 6):
    """Catmull-Rom through 2D or 3D points."""
    pts = [Vector(p) for p in points]
    ext = [pts[0] * 2 - pts[1], *pts, pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1 : i + 3]
        for k in range(steps):
            t = k / steps
            out.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (3 * p1 - p0 - 3 * p2 + p3) * t**3))
    out.append(pts[-1])
    return out


def frame_at(point: Vector, outward: Vector, up=Vector((0, 0, 1))) -> Matrix:
    """Local +X across, +Y out of the surface, +Z up."""
    y = outward.normalized()
    z = (up - y * up.dot(y)).normalized()
    m = Matrix((z.cross(y) * -1.0, y, z)).transposed().to_4x4()
    m.translation = point
    return m


# --- buckles ---------------------------------------------------------------------------------
def frame(bm, w, h, wire, depth, m: Matrix, corner: float) -> None:
    """A cast rounded-rectangle frame of even width: w x h outside, a softly flattened section."""
    hw, hh = w / 2 - wire / 2, h / 2 - wire / 2
    mid = outline(hw, hh, corner - wire / 2, (5, 5), 6)
    n = len(mid)
    rings = []
    for i, (x, z) in enumerate(mid):
        ax, az = mid[(i + 1) % n]
        bx, bz = mid[i - 1]
        t = Vector((ax - bx, 0.0, az - bz)).normalized()
        out = Vector((t.z, 0.0, -t.x))
        rings.append([m @ p for p in geo.ring(Vector((x, 0, z)), out, Vector((0, 1, 0)), 14, wire / 2, depth / 2, 2.9)])
    geo.grid_faces(bm, geo.add_rows(bm, rings), closed_u=True, closed_v=True)


def rod(bm, pts, r, m: Matrix, flat: float = 0.85) -> None:
    """A round-ended pin through local points."""
    pts = [Vector(p) for p in pts]
    d0, d1 = (pts[0] - pts[1]).normalized(), (pts[-1] - pts[-2]).normalized()
    path = [pts[0] + d0 * r * 0.75, pts[0] + d0 * r * 0.35, *pts, pts[-1] + d1 * r * 0.35, pts[-1] + d1 * r * 0.75]
    radii = [(r * 0.55, r * 0.55 * flat), (r * 0.9, r * 0.9 * flat), *[(r, r * flat)] * len(pts),
             (r * 0.9, r * 0.9 * flat), (r * 0.55, r * 0.55 * flat)]
    made = bmesh.new()
    geo.tube(made, path, radii, n=10, ref=(0, 1, 0))
    made.transform(m)
    tmp = bpy.data.meshes.new("tmp")
    made.to_mesh(tmp)
    made.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)


# --- materials -------------------------------------------------------------------------------
def _grain(tree, source):
    """A finer hide than the shared leather: small cells whose creases are also a shade darker, broad
    clouds of light and dark, and in between a mottle a few millimetres wide."""
    link = tree.links.new
    cells = next(n for n in tree.nodes if n.type == "TEX_VORONOI")
    cells.inputs["Scale"].default_value = 820.0
    bump = next(n for n in tree.nodes if n.type == "BUMP")
    bump.inputs["Strength"].default_value = 0.42
    clouds = source.node.inputs["Value"].links[0].from_node
    clouds.inputs["To Min"].default_value, clouds.inputs["To Max"].default_value = 0.90, 1.16

    def shade(sock, lo, hi, dark, light):
        remap = tree.nodes.new("ShaderNodeMapRange")
        for key, value in (("From Min", lo), ("From Max", hi), ("To Min", dark), ("To Max", light)):
            remap.inputs[key].default_value = value
        link(sock, remap.inputs["Value"])
        return remap.outputs["Result"]

    mottle = tree.nodes.new("ShaderNodeTexNoise")
    mottle.inputs["Scale"].default_value, mottle.inputs["Detail"].default_value = 170.0, 4.0
    link(cells.inputs["Vector"].links[0].from_socket, mottle.inputs["Vector"])
    both = tree.nodes.new("ShaderNodeMath")
    both.operation = "MULTIPLY"
    link(shade(cells.outputs["Distance"], 0.15, 0.60, 1.12, 0.90), both.inputs[0])
    link(shade(mottle.outputs["Fac"], 0.32, 0.68, 0.95, 1.10), both.inputs[1])
    tint = tree.nodes.new("ShaderNodeHueSaturation")
    link(both.outputs[0], tint.inputs["Value"])
    link(source, tint.inputs["Color"])
    return tint.outputs["Color"]


def leather(mats, name, colour, crease, rough, coat):
    new = name not in mats
    material = M.variant(mats, name, colour, rough=rough, coat=coat, kind="leather")
    if new and not material.name.startswith("R3_Clay"):
        tree = material.node_tree
        node = tree.nodes["Principled BSDF"]
        source = node.inputs["Base Color"].links[0].from_socket
        node.inputs["Specular IOR Level"].default_value = 0.30  # less white sky keeps the tan warm
        source = _grain(tree, source)
        attr = tree.nodes.new("ShaderNodeAttribute")
        attr.attribute_name = "seam"
        gain = tree.nodes.new("ShaderNodeMath")
        gain.operation = "MULTIPLY"
        gain.inputs[1].default_value = 0.92
        mix = tree.nodes.new("ShaderNodeMixRGB")
        mix.inputs["Color2"].default_value = spec.hex_to_linear(crease)
        tree.links.new(attr.outputs["Fac"], gain.inputs[0])
        tree.links.new(gain.outputs[0], mix.inputs["Fac"])
        tree.links.new(source, mix.inputs["Color1"])
        tree.links.new(mix.outputs["Color"], node.inputs["Base Color"])
    return material


def _uneven(material):
    """Thread that changes its brightness from stitch to stitch."""
    if not material.name.startswith("R3_Clay"):
        tree = material.node_tree
        tint = next(n for n in tree.nodes if n.type == "HUE_SAT")
        spread = tint.inputs["Value"].links[0].from_node
        spread.inputs["To Min"].default_value, spread.inputs["To Max"].default_value = 0.72, 1.12
        spread.inputs["Value"].links[0].from_node.inputs["Scale"].default_value = 150.0
    return material


def palette(mats) -> dict:
    return {
        "body": leather(mats, "pack_body", "#D7761E", "#5E2B09", 0.50, 0.06),
        "flap": leather(mats, "pack_flap", "#E08328", "#65310B", 0.47, 0.08),
        "strap": leather(mats, "pack_strap", "#C86C1B", "#562809", 0.46, 0.08),
        "under": leather(mats, "pack_under", "#B4641D", "#562809", 0.50, 0.06),
        "belt": leather(mats, "pack_belt", "#6C3B1D", "#371B0C", 0.50, 0.06),
        "thread": _uneven(M.variant(mats, "pack_thread", "#CB9550", rough=0.85, kind="grain", level=0.2)),
        "thread_belt": M.variant(mats, "pack_thread_belt", "#A8703F", rough=0.8),
        "gold": M.variant(mats, "pack_gold", "#EBBB58", rough=0.27, metal=1.0, kind="metal"),
        "blue": mats["uniform"],
    }


# --- pack ------------------------------------------------------------------------------------
def pack_body(p, matrix):
    bm, st = bmesh.new(), bmesh.new()
    hh, zc = (Z1 - Z0) / 2, (Z0 + Z1) / 2
    depth = 0.0880

    def place(a, b, h):
        z = zc + b
        return Vector((a * pack_half(z) / HALF_LOW, Y_IN + h / depth * (pack_back(z) - Y_IN), z))

    r = EDGE_R
    prof = [(0.012, 0.0, 0.6), (0.006, 0.0012, 0.4), (0.0015, 0.005, 0.1), (0.0, 0.012, 0.0), (0.0, 0.030, 0.0),
            (0.0, 0.050, 0.0), (0.0, depth - r * 1.6, 0.0)]
    # A piped seam where the gusset meets the back panel, half way round the edge.
    for deg in range(0, 91, 9):
        a = math.radians(deg)
        bump, seam = 0.0, 0.0
        prof.append((r * (1 - math.cos(a)) - bump, depth - r * (1 - math.sin(a)) + bump, seam))
    top = depth
    at = r * 1.02
    prof += [(at, top - 0.0004, 0.5), (at + 0.0009, top - 0.0014, 1.0), (at + 0.0020, top - 0.0013, 0.75),
             (at + 0.0034, top - 0.0003, 0.1), (at + 0.0046, top, 0.0)]
    s = at + 0.0072
    prof += [(s - 0.0018, top, 0.05), (s - 0.0007, top - 0.0005, 0.6), (s + 0.0007, top - 0.0005, 0.6),
             (s + 0.0018, top, 0.05), (s + 0.006, top + 0.0005, 0.0)]
    panel(bm, HALF_LOW, hh, 0.030, prof, place, ne=(10, 10), nc=9, r_min=0.012)
    # Stitch the U of the back panel, up to where the flap covers it.
    ring = outline(HALF_LOW - s, hh - s, 0.030 - s if s < 0.018 else 0.012, (1, 1), 8)
    n = 9
    left, bl, br, right = ring[n * 1 : n * 2], ring[n * 2 : n * 3], ring[n * 3 : n * 4], ring[:n]
    lift = FLAP_Z + 0.012 - zc
    line = [(left[-1][0], lift), *bl, *br, (right[0][0], lift)]
    stitches(st, line, top - 0.0001, place, **STITCH)
    return bm, st


def pack_flap(p):
    bm, st = bmesh.new(), bmesh.new()
    top = Z1 - EDGE_R + EDGE_R * math.pi / 2 + 0.040
    hh, vc = (top - FLAP_Z) / 2, (top + FLAP_Z) / 2
    hw = HALF_TOP - EDGE_R + EDGE_R * 0.95

    def base(a, b):
        v = vc + b
        # The skirt of the flap stands a little off the body, as thick leather does.
        q = back_surface(a, v)
        q.y += 0.0016 * ease((FLAP_Z + 0.03 - v) / 0.03)
        return q

    place = lifted(base, -1.0)
    prof = edge_profile(FLAP_T, base=0.0002, roll=0.0028, welt=0.0052, stitch_at=0.0098)
    panel(bm, hw, hh, 0.021, prof, place, ne=(22, 10), nc=8)
    s = 0.0098
    ring = outline(hw - s, hh - s, 0.0112, (1, 1), 8)
    n = 9
    left, bl, br, right = ring[n : 2 * n], ring[2 * n : 3 * n], ring[3 * n : 4 * n], ring[:n]
    line = [(left[-1][0], 0.030), *bl, *br, (right[0][0], 0.030)]
    stitches(st, line, FLAP_T - 0.0009, place, **STITCH)
    return bm, st


def pouch(side):
    """A flat side pocket with its own welt, and a short flap over its mouth."""
    bm, st, fl = bmesh.new(), bmesh.new(), bmesh.new()
    y0, y1, z0, z1 = 0.0640, 0.1115, 0.3170, 0.4680

    def surf(yc, zc, extra=0.0):
        def base(a, b):
            z = zc + b
            return Vector((side * (pack_half(z) - 0.002 - 0.003 * ease((z - 0.38) / 0.06) + extra), yc + a - 0.016 * ease((z - 0.38) / 0.10), z))

        return lifted(base, side)

    t = 0.0185
    hw, hh = (y1 - y0) / 2, (z1 - z0) / 2
    place = surf((y0 + y1) / 2, (z0 + z1) / 2)
    prof = [(0.004, -0.004, 1.0), (0.0, -0.002, 1.0), (0.0, 0.004, 0.4)]
    prof += edge_profile(t, base=0.004, roll=0.0068, welt=0.0078, stitch_at=0.0128, crown=0.0010, steps=6)[2:]
    panel(bm, hw, hh, 0.019, prof, place, ne=(4, 14), nc=8, r_min=0.006)
    ring = outline(hw - 0.0128, hh - 0.0128, 0.0070, (1, 1), 6)
    stitches(st, ring, t - 0.0009, place, closed=True, **STITCH)
    # The pocket's flap.
    f0, f1 = 0.4080, 0.4720
    place = surf(0.0850, (f0 + f1) / 2, t)
    hw, hh = 0.0195, (f1 - f0) / 2
    prof = edge_profile(0.0066, base=-0.004, roll=0.0036, stitch_at=0.0060)
    panel(fl, hw, hh, 0.0095, prof, place, ne=(4, 8), nc=7)
    ring = outline(hw - 0.0060, hh - 0.0060, 0.0044, (1, 1), 6)
    stitches(st, ring, 0.0066 - 0.0003, place, closed=True, **STITCH)
    return bm, fl, st


def pack_strap(side, straps, st, gold):
    x0 = STRAP_X * side
    t, lower_t = 0.0048, 0.0034

    def flap_y(z):
        return pack_back(z) + 0.0016 * ease((FLAP_Z + 0.03 - z) / 0.03) + FLAP_T

    def low_y(z):  # below the flap the tail lies on the lower strap
        return pack_back(z) + lower_t - 0.0004

    # Upper piece: stitched to the flap, pressed down by the top bar, a low roll over the flap's edge
    # in the window, pressed down by the lower bar, then a tail lying on the lower strap.
    ztop, zend = 0.4335, 0.3375
    bz, reach = BUCKLE_Z, 0.0188
    path = smooth([(flap_y(ztop) - 0.0004, ztop), (flap_y(0.424) - 0.0004, 0.424), (flap_y(0.4145) - 0.0008, 0.4145),
                   (flap_y(bz + reach) - 0.0016, bz + reach), (flap_y(0.3990) + 0.0016, 0.3990), (flap_y(0.3905) + 0.0032, 0.3895),
                   (flap_y(0.3905) + 0.0002, 0.3790), (low_y(bz - reach) - 0.0006, bz - reach), (low_y(0.3610) + 0.0004, 0.3610),
                   (low_y(0.349), 0.349), (low_y(zend) - 0.0002, zend)])
    base, length = strip_surface(x0, [(q[0], q[1]) for q in path])
    hw, turn = 0.0162, 0.4335 - bz
    yaw = math.tan(math.radians(BUCKLE_YAW)) * side

    def window(a, b):
        s = length / 2 - b
        q = base(a * (1.0 - 0.10 * math.exp(-(((s - turn) / 0.0135) ** 4))), -s)
        # The strap turns with its buckle, and the loose tail follows part of the way.
        q.y += yaw * a * (math.exp(-(((s - turn) / 0.021) ** 4)) + 0.35 * ease((s - turn - 0.012) / 0.012)
                          * (1.0 - math.exp(-(((s - turn) / 0.021) ** 4))))
        return q

    place = lifted(window, 1.0)
    panel(straps, hw, length / 2, 0.0052, edge_profile(t, base=-0.0012, stitch_at=0.0040, crown=0.0004),
          place, ne=(4, 44), nc=5, r_min=0.0012, shade=bar_shade(length / 2 - turn, 0.0170))
    i = 0.0040
    for a, b in ((0.0, 0.0185), (length - 0.0235, length)):
        # A closed box of thread at the top patch and on the tail, clear of the buckle.
        lo, hi = length / 2 - (b - i if a == 0.0 else b - i), length / 2 - (a + i if a == 0.0 else a)
        w = hw - i
        if a == 0.0:
            line = [(-w, lo), (-w, hi), (w, hi), (w, lo)]
        else:
            line = [(-w, hi), (-w, lo), (w, lo), (w, hi)]
        stitches(st, line, t - 0.0002, place, dash=0.0042, gap=0.0030, width=0.00080)
    # The lower strap comes up from under the pack and disappears behind the tail.
    pts = []
    for z in (0.372, 0.356, 0.340, 0.326):
        pts.append((pack_back(z) - 0.0002, z))
    r = EDGE_R
    for deg in (15, 35, 55, 75, 90):
        a = math.radians(deg)
        z = Z0 + r * (1 - math.sin(a))
        pts.append((pack_back(z) - r * (1 - math.cos(a)), z))
    pts.append((pack_back(Z0) - r - 0.020, Z0))
    path = smooth(pts, 4)
    base2, length2 = strip_surface(x0, [(q[0], q[1]) for q in path])
    place2 = lifted(lambda a, b: base2(a, b - length2 / 2), 1.0)
    panel(straps, 0.0118, length2 / 2, 0.003, edge_profile(lower_t, base=-0.002, roll=0.0016, crown=0.0002), place2,
          ne=(4, 36), nc=3, r_min=0.001)
    # Buckle.
    y_up, y_low = flap_y(bz + reach) - 0.0016 + t + 0.0037, low_y(bz - reach) - 0.0006 + t + 0.0037
    m = frame_at(Vector((x0, (y_up + y_low) / 2, bz)), Vector((yaw, 1, -(y_up - y_low) / (2 * reach))))
    frame(gold, 0.0494, 0.0464, 0.0087, 0.0083, m, 0.0100)
    rod(gold, [(0, 0.0014, 0.0180), (0, 0.0030, 0.0140), (0, 0.0030, 0.0090)], 0.0016, m)
    rod(gold, [(0, 0.0014, -0.0180), (0, 0.0022, -0.0138)], 0.0014, m)


def build_pack(p, matrix):
    out = []

    def obj(name, bm, mat, subsurf=1):
        out.append(geo.make_object(f"R5_{name}", bm, mat, matrix, subsurf=subsurf))

    body, thread = pack_body(p, matrix)
    obj("PackBody", body, p["body"])
    obj("PackBodyStitch", thread, p["thread"], 0)
    flap, thread = pack_flap(p)
    obj("PackFlap", flap, p["flap"])
    obj("PackFlapStitch", thread, p["thread"], 0)
    for side, tag in ((1, "L"), (-1, "R")):
        bm, fl, st = pouch(side)
        obj(f"PackPouch_{tag}", bm, p["body"])
        obj(f"PackPouchFlap_{tag}", fl, p["flap"])
        obj(f"PackPouchStitch_{tag}", st, p["thread"], 0)
    straps, st, gold = bmesh.new(), bmesh.new(), bmesh.new()
    for side in (1, -1):
        pack_strap(side, straps, st, gold)
    obj("PackStraps", straps, p["strap"])
    obj("PackStrapStitch", st, p["thread"], 0)
    obj("PackBuckles", gold, p["gold"])
    return out


# --- chest straps ----------------------------------------------------------------------------
class Cloth:
    """Where the uniform's skin is, in torso coordinates: the straps are laid on it, not on a guess."""

    def __init__(self, matrix: Matrix):
        verts, polys = [], []
        source = None
        for obj in bpy.data.objects:
            if obj.name.startswith("R5_Suit") and "Rest" not in obj.name and obj.type == "MESH":
                source = obj
        if source is not None:
            bpy.context.view_layer.update()
            graph = bpy.context.evaluated_depsgraph_get()
            ready = source.evaluated_get(graph)
            mesh = ready.to_mesh()
            local = matrix.inverted() @ source.matrix_world
            verts = [local @ v.co for v in mesh.vertices]
            polys = [tuple(q.vertices) for q in mesh.polygons]
            ready.to_mesh_clear()
        else:
            n = 72
            zs = [0.285 + 0.004 * i for i in range(66)]
            verts = [torso_point(z, math.tau * i / n, 0.0015)[0] for z in zs for i in range(n)]
            polys = [(j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i)
                     for j in range(len(zs) - 1) for i in range(n)]
        self.tree = BVHTree.FromPolygons(verts, polys)

    def at(self, guess: Vector) -> Vector:
        origin = Vector((guess.x * 0.45, 0.0, min(guess.z, 0.462)))
        ray = guess - origin
        hit = self.tree.ray_cast(origin, ray.normalized())[0]
        # A ray that leaves through a sleeve says nothing about the chest.
        if hit is None or abs((hit - origin).length - ray.length) > 0.016:
            return guess
        return hit


def even(rows: list, passes: int) -> list:
    """Smooths a list of vectors or numbers along the strap, ends fixed."""
    for _ in range(passes):
        rows = [rows[0], *[(rows[i - 1] + rows[i] * 2.0 + rows[i + 1]) * 0.25 for i in range(1, len(rows) - 1)], rows[-1]]
    return rows


class Strap:
    """A band laid on the cloth. points: (guess on the skin, height of the underside above it)."""

    def __init__(self, cloth: Cloth, points: list, half: float, follow: float = 0.85, calm: int = 3):
        # Even spacing along the band, so that smoothing treats every stretch alike.
        guess = smooth([q for q, _ in points], 6)
        high = [h.x for h in smooth([Vector((h, 0.0, 0.0)) for _, h in points], 6)]
        centre = even([cloth.at(q) for q in guess], calm)
        n = len(centre)
        self.pos, self.side, self.nor, curves = [], [], [], []
        for k in range(n):
            t = (centre[min(k + 1, n - 1)] - centre[max(k - 1, 0)]).normalized()
            q = centre[k]
            out = Vector((q.x, q.y, max(q.z - 0.47, 0.0) * 1.3)).normalized()
            across = t.cross(out).normalized()
            left, right = cloth.at(q - across * half), cloth.at(q + across * half)
            across = (right - left)
            across = (across - t * across.dot(t)).normalized()
            normal = across.cross(t).normalized()
            drop = ((left - q).dot(normal) + (right - q).dot(normal)) * 0.5 / (half * half)
            curves.append(min(max(drop, -14.0), 0.0) * follow)
            self.side.append(across)
            self.nor.append(normal)
        self.side = [v.normalized() for v in even(self.side, 6)]
        self.nor = [v.normalized() for v in even(self.nor, 6)]
        self.curve = even(curves, 6)
        self.pos = [q + v * h for q, v, h in zip(centre, self.nor, high)]
        self.cum = [0.0]
        for a, b in zip(self.pos, self.pos[1:]):
            self.cum.append(self.cum[-1] + (b - a).length)
        self.length = self.cum[-1]

    def base(self, a: float, s: float) -> Vector:
        """a across, s down the band from its start."""
        k = 0
        cum = self.cum
        while k < len(cum) - 2 and cum[k + 1] < s:
            k += 1
        t = (s - cum[k]) / (cum[k + 1] - cum[k])
        u = min(max(t, 0.0), 1.0)
        q = self.pos[k].lerp(self.pos[k + 1], t) if 0 <= t <= 1 else self.pos[k] + (self.pos[k + 1] - self.pos[k]) * t
        curve = self.curve[k] + (self.curve[k + 1] - self.curve[k]) * u
        return q + self.side[k].lerp(self.side[k + 1], u) * a + self.nor[k].lerp(self.nor[k + 1], u) * (curve * a * a)

    def s_at(self, z: float) -> float:
        """Distance down the band where its front passes height z."""
        for k in range(len(self.pos) - 1, 0, -1):
            lo, hi = self.pos[k], self.pos[k - 1]
            if lo.z <= z <= hi.z and lo.y < 0:
                return self.cum[k] - (z - lo.z) / max(hi.z - lo.z, 1e-6) * (self.cum[k] - self.cum[k - 1])
        return self.length

    def place(self, width=None):
        """place(a, b, h) for a panel centred on the band, b pointing up along it."""

        def base(a, b):
            s = self.length / 2 - b
            return self.base(a * (width(s) if width else 1.0), s)

        return lifted(base, -1.0)


def buckle_slide(rig, side) -> float:
    """A sleeve raised across the chest pushes the buckle down its strap: how far, in metres."""
    into = rig.torso.inverted()
    shoulder, elbow, wrist = (into @ v for v in rig.arms[side][:3])
    slide = 0.0
    for a, b in ((shoulder, elbow), (elbow, wrist)):
        for k in range(9):
            q = a.lerp(b, k / 8)
            # Only a sleeve in front of the chest counts; one hanging beside it does not.
            over = ease((-0.055 - q.y) / 0.045) * ease((0.115 - q.x * side) / 0.020) * ease((q.z - 0.405) / 0.025)
            slide = max(slide, over)
    return SLIDE * slide


def chest_strap(side, slide, cloth, straps, under, st, gold):
    t, bz, half = 0.0050, CHEST_BUCKLE_Z - slide, 0.0208

    def x_at(z):
        near = ease((0.462 - z) / 0.030)
        return side * (0.0545 + (0.462 - z) * 0.190 - 0.22 * slide * near)

    # Over the shoulder from the pack, under the cape, then down through the buckle with a roll in
    # its window to a hanging tab.
    up = slide / SLIDE  # 1 under a sleeve raised across the chest
    pts = [(Vector((side * x, y, z)), h) for x, y, z, h in
           ((0.066, 0.080, 0.468, 0.0), (0.066, 0.070, 0.490, -0.004), (0.067, 0.048, 0.512, -0.0074),
            (0.067, 0.012, 0.525, -0.0078), (0.064, -0.030, 0.518, -0.0074), (0.059, -0.058, 0.500, -0.0050 - 0.0030 * up))]
    # On top of the shoulder the band sinks into the cloth: no bare strap under a cape lifted by an arm.
    tail = bz - 0.0225, 0.3525
    low = [(tail[0] + (tail[1] - tail[0]) * k, h) for k, h in
           ((0.0, 0.0014 + 0.0020 * up), (0.267, 0.0024 + 0.0034 * up), (0.593, 0.0052 + 0.0028 * up), (1.0, 0.0088))]
    for z, h in ((0.482, -0.0024 - 0.0056 * up), (0.468 - 0.3 * slide, -0.0018 - 0.0050 * up), (bz + 0.0360, 0.0004), (bz + 0.0225, 0.0010),
                 (bz + 0.0120, 0.0030), (bz, 0.0078), (bz - 0.0120, 0.0030), *low):
        pts.append((torso_at_x(x_at(z), z)[0], h))
    band = Strap(cloth, pts, half)
    length, sb = band.length, band.s_at(bz)
    place = band.place(lambda s: 1.0 - 0.13 * math.exp(-(((s - sb) / 0.0135) ** 4)))
    panel(straps, half, length / 2, 0.0105, edge_profile(t, base=-0.0026, stitch_at=0.0046, crown=0.0004), place,
          ne=(6, 72), nc=6, r_min=0.004, shade=bar_shade(length / 2 - sb, 0.0165))
    i = 0.0046
    top, down, low = (length / 2 - band.s_at(z) for z in (0.496, bz + 0.0250, bz - 0.0255))
    for w in (half - i, i - half):
        stitches(st, [(w, top), (w, down)], t - 0.0002, place, count=8, **STITCH)
    ring = outline(half - i, length / 2 - i, 0.0060, (1, 1), 6)
    stitches(st, [(i - half, low), *ring[14:28], (half - i, low)], t - 0.0002, place, count=11, **STITCH)
    # The lower half of the same strap: it leaves the chest strap's outer edge, follows the armhole
    # and levels out under the arm, so that it reaches the pack square to its side.
    loop = [(torso_at_x(side * x, z)[0], h) for x, z, h in
            ((0.0640, 0.4860, -0.0070), (0.0665, 0.4740, -0.0062), (0.0710, 0.4600, -0.0048), (0.0770, 0.4460, -0.0026),
             (0.0840, 0.4330, -0.0004))]
    for z, deg in ((0.4205, 66.0), (0.4110, 82.0), (0.4055, 98.0), (0.4025, 116.0), (0.4015, 134.0)):
        loop.append((torso_point(z, math.radians(deg) * side)[0], 0.0004))
    hw = 0.0158
    band_u = Strap(cloth, loop, hw, calm=12)
    t = 0.0038
    panel(under, hw, band_u.length / 2, 0.004, edge_profile(t, base=-0.0034, roll=0.0018, stitch_at=0.0042),
          band_u.place(), ne=(6, 60), nc=3)
    end = band_u.length / 2
    for w in (hw - 0.0042, 0.0042 - hw):
        stitches(st, [(w, end - 0.030), (w, 0.004 - end)], t - 0.0002, band_u.place(), count=17, **STITCH)
    # The buckle sits square on the strap.
    e = 0.006
    point = band.base(0.0, sb)
    axis = (band.base(0.0, sb - e) - band.base(0.0, sb + e)).normalized()
    axis = (axis + Vector((0.0, 0.0, 0.9))).normalized()  # nearly upright, as in the reference
    normal = lifted(lambda a, b: band.base(a, sb - b), -1.0)(0.0, 0.0, 1.0) - point
    m = frame_at(point + normal * 0.0010, normal, axis)
    frame(gold, 0.0580, 0.0500, 0.0095, 0.0088, m, 0.0106)
    rod(gold, [(0, 0.0014, 0.0195), (0, 0.0046, 0.0150), (0, 0.0048, 0.0098)], 0.0017, m)
    rod(gold, [(0, 0.0014, -0.0195), (0, 0.0034, -0.0150)], 0.0014, m)


def build_chest(p, rig):
    matrix = rig.torso
    cloth = Cloth(matrix)
    straps, under, st, gold = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    for side in (1, -1):
        chest_strap(side, buckle_slide(rig, side), cloth, straps, under, st, gold)
    return [geo.make_object("R5_ChestStraps", straps, p["strap"], matrix, subsurf=1),
            geo.make_object("R5_ChestUnderStraps", under, p["under"], matrix, subsurf=1),
            geo.make_object("R5_ChestStitch", st, p["thread"], matrix, subsurf=0),
            geo.make_object("R5_ChestBuckles", gold, p["gold"], matrix, subsurf=1)]


# --- belt ------------------------------------------------------------------------------------
def belt_surface(off: float):
    """a runs round the waist (metres, from the front towards +X), b up from the belt's centre."""
    n = 720
    ring = [torso_point(BELT_Z, math.tau * i / n, 0.0) for i in range(n + 1)]
    cum = [0.0]
    for (q, _), (r, _) in zip(ring, ring[1:]):
        cum.append(cum[-1] + (r - q).length)
    total = cum[-1]

    def base(a, b):
        a = a % total
        lo, hi = 0, n
        while hi - lo > 1:
            mid = (lo + hi) // 2
            lo, hi = (mid, hi) if cum[mid] <= a else (lo, mid)
        t = lo + (a - cum[lo]) / (cum[hi] - cum[lo])
        return torso_point(BELT_Z + b, math.tau * t / n, off)[0]

    return base, total


def build_belt(p, matrix):
    bm, st = bmesh.new(), bmesh.new()
    base, total = belt_surface(0.0010)
    place = lifted(base, 1.0)
    layer = seam_layer(bm)
    hh, t = BELT_H / 2, 0.0062
    half = edge_profile(t, base=-0.0020, roll=0.0024, stitch_at=0.0046, crown=0.0003)
    section = [(-(hh - i), h, s) for i, h, s in half] + [(hh - i, h, s) for i, h, s in reversed(half)]
    n = 96
    rows = []
    for b, h, s in section:
        row = []
        for k in range(n):
            v = bm.verts.new(place(total * k / n, b, h))
            v[layer] = s
            row.append(v)
        rows.append(row)
    geo.grid_faces(bm, rows, closed_u=True, closed_v=True)
    i = 0.0046
    for b in (hh - i, i - hh):
        stitches(st, [(total * k / 180, b) for k in range(180)], t - 0.0003, place, closed=True, dash=0.0052, gap=0.0036,
                 width=0.00080)
    # The free end: a second layer that starts, already at its full height, under the buckle's side bar
    # and runs round to the wearer's left hip. Inside the buckle there is one strap and one pair of seams.
    a0, a1, te = -0.0310, 0.118, 0.0036
    end = lambda a, b, h: place((a0 + a1) / 2 + a, b, h + t - 0.0008)  # noqa: E731
    panel(bm, (a1 - a0) / 2, hh - 0.0004, 0.0110, edge_profile(te, base=-0.0015, roll=0.0018, stitch_at=0.0046), end,
          ne=(46, 4), nc=6)
    ring = outline((a1 - a0) / 2 - i, hh - 0.0004 - i, 0.0065, (1, 1), 6)
    stitches(st, ring, te - 0.0003, end, closed=True, dash=0.0052, gap=0.0036, width=0.00080)
    # The buckle is cast to the curve of the waist, so its whole back rests on the leather.
    gold = bmesh.new()
    flat = Matrix.Identity(4)
    frame(gold, 0.0650, 0.0550, 0.0108, 0.0086, flat, 0.0118)
    rod(gold, [(0.0265, 0.0010, 0.0), (0.0205, 0.0014, 0.0), (0.0120, -0.0022, 0.0)], 0.0032, flat)
    rest = t - 0.0008 + te - 0.0012 + 0.0043
    for v in gold.verts:
        v.co = place(-v.co.x, 0.0, rest + v.co.y) + Vector((0.0, 0.0, v.co.z))
    return [geo.make_object("R5_Belt", bm, p["belt"], matrix, subsurf=1),
            geo.make_object("R5_BeltStitch", st, p["thread_belt"], matrix, subsurf=0),
            geo.make_object("R5_BeltBuckle", gold, p["gold"], matrix, subsurf=1)]


def build(mats, rig):
    p = palette(mats)
    return [*build_belt(p, rig.torso), *build_chest(p, rig), *build_pack(p, rig.torso)]
