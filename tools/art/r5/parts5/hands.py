"""Cream gloves: a two-roll cuff and a mitten with finger grooves and a thumb.

One hand is sculpted once, flat and open, as a signed distance field (gun.py has the small SDF kit).
Every pose bends that same mesh: the fingers slide along a curve in the hand's XZ plane and the thumb
along a curve of its own, so the vertex order never changes. For a hand that holds the gun the curves
are laid round the section of the held bar (rig.grips), so the glove always lies on it.

Hand axes (rig.py): +X fingers, -Z palm; the thumb is on -Y for the left hand, +Y for the right.
"""

from __future__ import annotations

import functools
import math

import bmesh
import bpy
import numpy as np
from mathutils import Vector

from bust import geo, spec
from bust import mats as M
from bust.rig import frame_from
from parts5 import gun
from parts5.gun import cached, mesh, smin, to_object

VOXEL = 0.00125
KNUCKLE = 0.036
# Fingers from the thumb side: y at the knuckle, y at the tip, tip x, radius across.
FINGERS = [(-0.0262, -0.0236, 0.0830, 0.0126), (-0.0088, -0.0080, 0.0890, 0.0128),
           (0.0092, 0.0082, 0.0885, 0.0126), (0.0264, 0.0226, 0.0825, 0.0120)]
FINGER_DEEP = 0.0232  # half a finger's thickness from back to palm, and the radius of its tip seen from the side
# The first finger is sculpted splayed as well, so it has a skin of its own and can reach for the trigger.
INDEX_ROOT = np.array([0.0290, -0.0252, 0.0])
KNUCKLE_GAPS = (0.0002, 0.0178)  # y between the last three fingers
FIRST_GAP = -0.0176  # y between the first finger and the next, once it is folded in
# The grooves between the fingers are cut this much deeper than the round fingers alone would leave them, and
# this wide: a soldier 80 pixels tall still has to show them.
GROOVE_DEEP, GROOVE_WIDE = 0.0058, 0.0031
INDEX_SPLAY = math.radians(27.0)
THUMB_BASE = np.array([0.0060, -0.0230, -0.0050])
# Sculpted spread wide, so all of its skin is free; every pose folds it in from there.
THUMB_TIP = np.array([0.0300, -0.0710, -0.0120])
THUMB_HANGS = np.array([0.0390, -0.0480, -0.0150])  # where its tip is when the hand hangs open
THUMB_R = (0.0175, 0.0155)
SHADE, SHADE_COLOUR = "glove_shade", "#A8785A"


# --- the open hand ---------------------------------------------------------------------------
def _soft(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _capsule(p, a, b, ra: float, rb: float):
    a, b = np.asarray(a), np.asarray(b)
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0.0, 1.0)
    return np.linalg.norm(p - a - t[:, None] * ab, axis=1) - (ra + (rb - ra) * t)


def _finger(p, a, b, ra: float, rb: float, edge: int = 0):
    """A finger from a to b in the hand's plane: a deep oval with a squarish section, so neighbours meet in a
    narrow groove under a flat back, and a tip that is a half circle seen from the side. edge +1 or -1 rounds off
    the side that looks that way, for a finger with no neighbour there."""
    a, b = np.asarray(a), np.asarray(b)
    ab = b - a
    size = np.linalg.norm(ab)
    along = (p - a) @ ab / size
    t = np.clip(along / size, 0.0, 1.0)
    past = along - t * size
    across = ((p[:, 1] - a[1]) * ab[0] - (p[:, 0] - a[0]) * ab[1]) / size
    radius = ra + (rb - ra) * t
    deep = FINGER_DEEP - 0.0014 * t
    n = 2.5 - 0.6 * _soft(across * edge / radius * 2.0)
    k = ((np.hypot(past, p[:, 2]) / deep) ** n + (np.abs(across) / radius) ** n) ** (1.0 / n)
    return (k - 1.0) * np.minimum(radius + 0.35 * np.abs(p[:, 2]) * (deep - radius) / deep, deep)


def _ellipsoid(p, centre, radii):
    q = (p - centre) / radii
    k0 = np.linalg.norm(q, axis=1)
    k1 = np.linalg.norm(q / radii, axis=1)
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-9)


def _index(p):
    """The first finger, turned about its knuckle away from the others."""
    y0, y1, tip, r = FINGERS[0]
    c, s = math.cos(INDEX_SPLAY), math.sin(INDEX_SPLAY)
    end = np.array([tip - FINGER_DEEP, y1, 0.0]) - INDEX_ROOT
    end = INDEX_ROOT + np.array([end[0] * c + end[1] * s, end[1] * c - end[0] * s, 0.0])
    return np.minimum(_finger(p, (0.014, y0 * 0.90, 0.0), INDEX_ROOT, r * 1.03, r), _finger(p, INDEX_ROOT, end, r, r, -1))


def _groove(p, gaps=KNUCKLE_GAPS):
    """1 in the middle of a groove between two fingers, 0 beside it and on the back of the hand."""
    near = 0.0
    for y in gaps:
        middle = y * (1.0 - 0.13 * np.clip((p[:, 0] - KNUCKLE) / 0.050, 0.0, 1.0))
        near = np.maximum(near, np.exp(-(((p[:, 1] - middle) / GROOVE_WIDE) ** 2)))
    # Shallower again at the tips, which would be thinned to claws.
    return near * _soft((p[:, 0] - 0.0300) / 0.0200) * (1.0 - 0.90 * _soft((p[:, 0] - 0.0580) / 0.0190))


def _palm(p):
    """Palm, wrist and the last three fingers. Their grooves are deepest at the tips and fade towards the knuckles."""
    wrist = _capsule(p * [1, 0.90, 1.0], (-0.030, 0, 0), (0.004, 0, 0), 0.0285, 0.0290)
    palm = _ellipsoid(p, (0.024, 0.0005, 0.0), (0.045, 0.0415, 0.0285))
    d = smin(wrist, palm, 0.018)
    fade = _soft((0.0580 - p[:, 0]) / 0.0260)
    fingers = None
    for i, (y0, y1, tip, r) in enumerate(FINGERS[1:]):
        f = _finger(p, (0.014, y0 * 0.90, 0.0), (tip - FINGER_DEEP, y1, 0.0), r * 1.03, r, i // 2)
        fingers = f if fingers is None else smin(fingers, f, 0.0028 + 0.0044 * fade)
    return smin(d, fingers, 0.0120) + GROOVE_DEEP * _groove(p)


def _mitt(p):
    """The hand without its thumb."""
    return smin(_palm(p), _index(p), 0.0060)


def _thumb(p):
    middle = (THUMB_BASE + THUMB_TIP) / 2 + np.array([-0.0012, -0.0028, 0.0])
    a = _capsule(p, THUMB_BASE, middle, THUMB_R[0], 0.0158)
    return smin(a, _capsule(p, middle, THUMB_TIP, 0.0158, THUMB_R[1]), 0.004)


def _hand(p):
    return smin(_mitt(p), _thumb(p), 0.0030)


@functools.lru_cache(maxsize=1)
def _rest():
    """The sculpt with its first finger folded in beside the others: vertices, faces, how far each
    vertex belongs to the thumb and to the first finger, and the thumb's own coordinates."""
    verts, faces = cached("hand", __file__, lambda: mesh(_hand, (-0.064, -0.094, -0.036), (0.094, 0.048, 0.036), VOXEL))
    axis = (THUMB_TIP - THUMB_BASE) / np.linalg.norm(THUMB_TIP - THUMB_BASE)
    along = (verts - THUMB_BASE) @ axis
    weight = _soft((_mitt(verts) - _thumb(verts)) / 0.012 + 0.45) * _soft((along + 0.004) / 0.020)
    # The thumb's own coordinates: along, across (away from the palm's edge), and up (back of the hand).
    up = np.array([0.0, 0.0, 1.0]) - axis * axis[2]
    up /= np.linalg.norm(up)
    across = np.cross(axis, up)
    local = np.stack([along, (verts - THUMB_BASE) @ across, (verts - THUMB_BASE) @ up], -1)
    out = verts - INDEX_ROOT
    c, s = math.cos(INDEX_SPLAY), math.sin(INDEX_SPLAY)
    index = _soft((_palm(verts) - _index(verts)) / 0.0045 + 0.5) * _soft((out[:, 0] * c - out[:, 1] * s + 0.004) / 0.018)
    index = index * (1.0 - weight)
    turn = INDEX_SPLAY * index
    c, s = np.cos(turn), np.sin(turn)
    verts = INDEX_ROOT + np.stack([out[:, 0] * c - out[:, 1] * s, out[:, 1] * c + out[:, 0] * s, out[:, 2]], -1)
    return verts, faces, weight, local, index


@functools.lru_cache(maxsize=1)
def _web():
    """Where the skin between thumb, palm and first finger has to give, and the mesh's edges there."""
    verts, faces, weight, local, first = _rest()
    edge = np.unique(np.sort(np.concatenate([faces[:, [k, (k + 1) % 4]] for k in range(4)]), axis=1), axis=0)
    give = np.maximum(4.0 * weight * (1.0 - weight), 4.0 * first * (1.0 - first))
    near = np.linalg.norm(verts - THUMB_BASE - np.array([0.012, -0.010, 0.0]), axis=1)
    give = np.maximum(give, np.clip((0.034 - near) / 0.012, 0.0, 1.0) * (local[:, 0] < 0.030))
    degree = np.bincount(edge.ravel(), minlength=len(verts))
    for _ in range(12):
        total = np.bincount(edge[:, 0], give[edge[:, 1]], len(verts)) + np.bincount(edge[:, 1], give[edge[:, 0]], len(verts))
        give = np.maximum(give, total / degree * 0.97)
    keep = np.nonzero(give > 0.02)[0]
    spot = np.full(len(verts), -1)
    ring = edge[np.isin(edge, keep).any(axis=1)]
    used = np.unique(ring)
    spot[used] = np.arange(len(used))
    ring = spot[ring]
    return used, ring, np.where(give[used] > 0.02, give[used], 0.0), np.bincount(ring.ravel(), minlength=len(used))


def _ease(points, rounds: int):
    """Relaxes the web of a bent thumb, so it stays one soft saddle instead of a stretched sheet."""
    used, edge, give, degree = _web()
    at = points[used]
    a, b, n = edge[:, 0], edge[:, 1], len(used)
    for _ in range(rounds):
        mean = np.stack([np.bincount(a, at[b, k], n) + np.bincount(b, at[a, k], n) for k in range(3)], -1) / degree[:, None]
        at = at + (mean - at) * (0.65 * give)[:, None]
    points = points.copy()
    points[used] = at
    return points


THUMB_LEN = float(np.linalg.norm(THUMB_TIP - THUMB_BASE))


# --- curves the fingers and thumb follow -----------------------------------------------------
def _section(px_, pz, grasp):
    """Signed distance to the held bar's section and its outward normal, in the hand's XZ plane."""
    c, s = math.cos(grasp.turn), math.sin(grasp.turn)
    dx, dz = px_ - grasp.centre[0], pz - grasp.centre[1]
    u, v = dx * c - dz * s, dx * s + dz * c
    a, b = grasp.half[0] - grasp.corner, grasp.half[1] - grasp.corner
    qu, qv = abs(u) - a, abs(v) - b
    if qu > 0 and qv > 0:
        length = math.hypot(qu, qv)
        nu, nv, d = qu / length, qv / length, length
    elif qu > qv:
        nu, nv, d = 1.0, 0.0, qu
    else:
        nu, nv, d = 0.0, 1.0, qv
    nu, nv = math.copysign(nu, u), math.copysign(nv, v)
    return d - grasp.corner, (nu * c + nv * s, -nu * s + nv * c)


def _follow(start, heading: float, length: float, grasp, gap, turn_way: float, tightest: float, steps: int = 90):
    """Marches from start, bending towards the path that stays gap(s) off the bar. heading is the
    angle from +X towards -Z. turn_way +1 goes round the bar the way the fingers curl."""
    x, z = start
    ds = length / steps
    out = [(x, z, heading)]
    for i in range(steps):
        s = i * ds
        d, (nx, nz) = _section(x, z, grasp)
        # Tangent of the offset path, then a pull towards it.
        tx, tz = (-nz, nx) if turn_way < 0 else (nz, -nx)
        pull = max(min((d - gap(s)) / 0.012, 1.2), -1.2)
        want = math.atan2(-(tz - nz * pull), tx - nx * pull)
        delta = (want - heading + math.pi) % math.tau - math.pi
        limit = ds / tightest
        heading += max(min(delta, limit), -limit)
        x += math.cos(heading) * ds
        z -= math.sin(heading) * ds
        out.append((x, z, heading))
    return np.array(out)


def _arc(zones, stretch: float, length: float = 0.10, steps: int = 90):
    """A curve that bends by the given angles: zones is a list of (centre s, half width, radians)."""
    ds = length / steps
    x = z = heading = 0.0
    out = [(0.0, 0.0, 0.0)]
    for i in range(steps):
        s = (i + 0.5) * ds
        for centre, half, angle in zones:
            if abs(s - centre) < half:
                heading += angle * ds * (1 + math.cos(math.pi * (s - centre) / half)) / (2 * half)
        step = ds * (1.0 + (stretch - 1.0) * min(max((s - KNUCKLE) / 0.014, 0.0), 1.0))
        x += math.cos(heading) * step
        z -= math.sin(heading) * step
        out.append((x, z, heading))
    return np.array(out)


def _sample(curve, length: float, s):
    """Positions and headings at arc lengths s (straight on beyond both ends)."""
    grid = np.linspace(0.0, length, len(curve))
    inside = np.clip(s, 0.0, length)
    x, z, h = (np.interp(inside, grid, curve[:, i]) for i in range(3))
    rest = s - inside
    return x + np.cos(h) * rest, z - np.sin(h) * rest, h


def _press(z, inner: float):
    """Squeezes the palm side of a finger in a tight bend so it cannot fold through itself."""
    return np.where(z < 0.0, -inner * np.tanh(-z / inner), z)


def _bezier(points, t):
    a, b, c, d = (np.asarray(q, dtype=float) for q in points)
    t = t[:, None]
    e = np.clip(t, 0.0, 1.0)
    at = a * (1 - e) ** 3 + 3 * b * e * (1 - e) ** 2 + 3 * c * e * e * (1 - e) + d * e**3
    tangent = 3 * ((b - a) * (1 - e) ** 2 + 2 * (c - b) * e * (1 - e) + (d - c) * e * e)
    return at + tangent * (t - e), tangent / np.linalg.norm(tangent, axis=1, keepdims=True)


# --- shaping ---------------------------------------------------------------------------------
FIST_THUMB = ((0.004, -0.023, -0.008), (0.026, -0.044, -0.010), (0.042, -0.040, -0.040), (0.036, -0.012, -0.050))
OPEN_THUMB = (THUMB_BASE, THUMB_BASE + (THUMB_HANGS - THUMB_BASE) / 3 + np.array([0, -0.004, -0.002]),
              THUMB_BASE + (THUMB_HANGS - THUMB_BASE) * 2 / 3 + np.array([0.001, -0.003, -0.007]),
              THUMB_HANGS + np.array([0.002, 0.004, -0.014]))


LONG = 1.0  # an open mitten's fingers are drawn out this much
BIG = 1.05  # and an empty hand is a little larger than one that has to fit round the gun


def _fist(curl: float) -> float:
    """0 for a relaxed open hand, 1 for a closed one."""
    return min(max((curl - 0.25) / 1.05, 0.0), 1.0)


HOLLOW = (0.0245, -0.0240)  # the middle of the space a fist closes round, (x, z)


def _free_hand(verts, curl: float):
    """An empty hand: curl 0.25 hangs relaxed, 1.3 and above is a closed fist."""
    k = _fist(curl)
    relaxed = 0.10 + 0.22 * min(curl, 0.25) / 0.25
    zones = [(0.044, 0.026, relaxed * 0.6 + k * 1.50), (0.068, 0.022, relaxed * 0.4 + k * 1.62),
             (0.087, 0.013, k * 1.25)]
    curve = _arc(zones, LONG + (1.30 - LONG) * k)
    inner = 0.050 + (0.0330 - 0.050) * k ** 0.5
    x, z, h = _sample(curve, 0.10, verts[:, 0])
    thick = _press(verts[:, 2], inner)
    # An open mitten is a plump sausage seen from its edge.
    along = verts[:, 0] - 0.036
    thick = thick * (1.0 + 0.28 * (1.0 - k) * np.exp(-((along / np.where(along > 0.0, 0.052, 0.024)) ** 2)))
    # The ball of the hand fills the gap that closed finger tips would leave under the cuff, and the bend is stuffed.
    heel = 0.95 - 0.70 * _soft((-verts[:, 1] - 0.008) / 0.022)  # less of it under the thumb
    thick = np.where(thick < 0.0, thick * (1.0 + k * (heel * np.exp(-(((verts[:, 0] - 0.016) / 0.024) ** 2)) + 0.36 * np.exp(-(((verts[:, 0] - 0.056) / 0.014) ** 2)))), thick)
    # The knuckles stand up a little when the hand closes.
    thick = thick * (1.0 + 0.06 * k * np.exp(-((verts[:, 0] - 0.046) / 0.012) ** 2) * (thick > 0))
    # Tight cloth sinks in between the knuckles.
    dip = sum(np.exp(-(((verts[:, 1] - y) / 0.0034) ** 2)) for y in KNUCKLE_GAPS)
    thick = thick - 0.0042 * k * dip * _soft((verts[:, 0] - 0.030) / 0.022) * _soft(thick / 0.014)
    # The knuckles of a fist lie on an arc: the outer fingers sit further back.
    x = x - k * 0.17 * _soft((verts[:, 0] - 0.010) / 0.030) * verts[:, 1] ** 2 / 0.036
    x, z = x + np.sin(h) * thick, z + np.cos(h) * thick
    # The hollow in the middle of a fist is drawn together, so nothing opens at its two edges.
    dx, dz = x - HOLLOW[0], z - HOLLOW[1]
    pull = 0.86 * k * (1.0 - _soft((np.hypot(dx, dz) - 0.0045) / 0.0150))
    fingers = np.stack([x - dx * pull, verts[:, 1], z - dz * pull], -1)
    thumb = [np.asarray(a) * (1 - k) + np.asarray(b) * k for a, b in zip(OPEN_THUMB, FIST_THUMB)]
    return fingers, thumb


CLIMB = 0.022  # the left hand's finger tips end this far up the fore-end's far side
LEFT_REACH = 1.30  # and never stretch further than this: they stop short of the right fist, with the dark gun between them


def _reach(curve, step: float, grasp) -> float:
    """How far the fingers must stretch to end CLIMB up the far side of the bar."""
    s, c = math.sin(grasp.turn), math.cos(grasp.turn)
    dx, dz = curve[:, 0] - grasp.centre[0], curve[:, 1] - grasp.centre[1]
    across, up = dx * c - dz * s, dx * s + dz * c
    there = np.nonzero((across > grasp.half[0]) & (up < grasp.half[1] - CLIMB))[0]
    end = (there[0] if len(there) else len(curve)) * step
    return min(max((end - 0.030) / 0.0500, 1.10), LEFT_REACH)


# Where the left thumb rests on the fore-end, in gun coordinates: its tip, the way it points there, and how it sets out.
REST_TIP = (0.0382, -0.1580, -0.0170)
REST_WAY = (-0.03, -0.94, 0.34)
REST_ROOT = (-0.004, -0.014, 0.008)
TRIGGER = (-0.0130, -0.0440, -0.0505)  # where the first finger's tip rests, in gun coordinates
TRIGGER_WAY = (0.88, -0.47, 0.02)  # and the way it points there: through the guard from the right


def _to_trigger(verts, first, fingers, curve, length: float, reach: float, grasp):
    """Takes the first finger off the grip and lays it along the frame, its tip on the trigger."""
    flip = np.array([1.0, -1.0, 1.0])  # the right hand is shaped as a left one
    into = np.array(grasp.into)
    tip = (into[:3, :3] @ TRIGGER + into[:3, 3]) * flip
    way = into[:3, :3] @ TRIGGER_WAY * flip
    way /= np.linalg.norm(way)
    s0, root_y = 0.026, FINGERS[0][0]
    x0, z0, h0 = _sample(curve, length, np.array([s0]))
    root = np.array([x0[0], root_y, z0[0]])
    head = np.array([math.cos(h0[0]), 0.0, -math.sin(h0[0])])
    span = np.linalg.norm(tip - root)
    path = (root, root + head * span * 0.34, tip - way * span * 0.36, tip)
    end = FINGERS[0][2] - 0.0126
    along = (verts[:, 0] - s0) / (end - s0)
    at, tangent = _bezier(path, along)
    out = np.array([math.sin(h0[0]), 0.0, math.cos(h0[0])])
    up = out - tangent * (tangent @ out)[:, None]
    up /= np.linalg.norm(up, axis=1, keepdims=True)
    side = np.cross(up, tangent)
    # A pointing finger is rounder than one of a closed row, but keeps a full tip that fills the guard.
    slim = (1.0 - 0.33 * _soft(along * 1.3)) * (1.0 + 0.34 * _soft((along - 0.74) / 0.40))
    line = FINGERS[0][0] + (FINGERS[0][1] - FINGERS[0][0]) * np.clip((verts[:, 0] - 0.014) / 0.055, 0.0, 1.0)
    lone = at + side * ((verts[:, 1] - line) * (1.0 + 0.20 * _soft(along * 2.0)))[:, None] + up * (verts[:, 2] * slim)[:, None]
    return fingers + (lone - fingers) * first[:, None]


def _held_hand(verts, first, grasp, left: bool):
    """Fingers and thumb round the held bar from both sides. The right hand takes the pistol grip with
    its first finger along the guard; the left one cups the fore-end from below."""
    def gap(s):
        t = min(max((s - 0.030) / 0.030, 0.0), 1.0)
        return 0.0210 + (0.0160 - 0.0210) * t

    tight = 0.0205 if left else 0.0235
    reach = _reach(_follow((0.0, 0.0), 0.0, 0.18, grasp, gap, 1.0, tight, 180), 0.001, grasp) if left else 1.34
    length = 0.10 * reach
    curve = _follow((0.0, 0.0), 0.0, length, grasp, gap, 1.0, tight)
    # Fingers that run askew meet the bar's edge one after the other.
    shift = -verts[:, 1] * math.tan(grasp.slant)
    s = verts[:, 0] - shift
    s = np.where(s > 0.030, 0.030 + (s - 0.030) * reach, s)
    x, z, h = _sample(curve, length, s)
    x = x + shift
    thick = _press(verts[:, 2], 0.030)
    if left:
        # Its knuckles stand out below the fore-end, with the cloth sunk in between them.
        row = np.exp(-(((verts[:, 0] - 0.043) / 0.013) ** 2)) + 0.7 * np.exp(-(((verts[:, 0] - 0.066) / 0.010) ** 2))
        dip = sum(np.exp(-(((verts[:, 1] - y) / 0.0042) ** 2)) for y in (-0.0176, *KNUCKLE_GAPS))
        thick = thick + (0.0030 * row - 0.0034 * dip * _soft((verts[:, 0] - 0.024) / 0.022) * _soft((0.082 - verts[:, 0]) / 0.026)) * _soft(thick / 0.014)
    fingers = np.stack([x + np.sin(h) * thick, verts[:, 1], z + np.cos(h) * thick], -1)
    if not left:
        fingers = _to_trigger(verts, first, fingers, curve, length, reach, grasp)
    start = (0.004, -0.008)
    around = _follow(start, math.pi * 0.55, 0.080, grasp, lambda s: 0.0125, -1.0, 0.0150)
    if left:
        # The thumb lies forward along the near side of the fore-end, rising a little.
        into = np.array(grasp.into)
        tip, way = (into[:3, :3] @ v for v in (np.array(REST_TIP), np.array(REST_WAY)))
        tip = tip + into[:3, 3]
        return fingers, [THUMB_BASE, THUMB_BASE + into[:3, :3] @ REST_ROOT, tip - way * 0.024, tip]
    pts = []
    for f, y in ((0.0, -0.0235), (0.33, -0.0330), (0.68, -0.0300), (1.0, -0.0260)):
        row = around[int(round(f * 72))]
        pts.append((row[0], y, row[1]))
    # Cubic through the four samples.
    q = np.array(pts)
    b = (-5 * q[0] + 18 * q[1] - 9 * q[2] + 2 * q[3]) / 6
    c = (2 * q[0] - 9 * q[1] + 18 * q[2] - 5 * q[3]) / 6
    return fingers, [q[0], b, c, q[3]]


# Where a fist rolls in on itself its edges leave a hole: from, to (x, z), radius, and the edge's y.
FIST_HOLES = (((0.0255, -0.0215), (0.0270, -0.0330), 0.0130, 0.0390), ((0.0340, -0.0100), (0.0360, -0.0180), 0.0110, -0.0385))


def _plug(points, k: float):
    """Lifts the bottom of those holes along y until only a shallow crease is left."""
    out = points.copy()
    for a, b, radius, face in FIST_HOLES:
        a, ab = np.array(a), np.array(b) - np.array(a)
        q = points[:, [0, 2]] - a
        away = np.linalg.norm(q - np.clip(q @ ab / (ab @ ab), 0.0, 1.0)[:, None] * ab, axis=1)
        edge = abs(face) - 24.0 * np.maximum(-points[:, 2] - 0.0200, 0.0) ** 2
        depth = np.maximum(edge - points[:, 1] * math.copysign(1.0, face), 0.0)
        level = 0.0026 * np.tanh(depth / 0.0026) + 0.08 * depth
        near = _soft((radius - away) / (0.7 * radius)) * _soft((0.060 - depth) / 0.020)
        out[:, 1] += math.copysign(1.0, face) * 0.7 * k * near * (depth - level)
    return out


def _lie_flat(points, weight, into):
    """Presses the left thumb flat against the near side of the gun, along +X in gun coordinates."""
    near = np.nonzero(weight > 0.02)[0]
    p = (points[near] - into[:3, 3]) @ into[:3, :3]
    for _ in range(3):
        d = smin(gun._shell(p), gun._hull(p, 449, 690, 235, 331, 0.0245, 0.0110, 0.0060), 0.0040)
        p[:, 0] += np.maximum(-0.0004 - d, 0.0) * (p[:, 0] > 0.0) * _soft(weight[near] * 2.0)
    out = points.copy()
    out[near] = p @ into[:3, :3].T + into[:3, 3]
    return out


def shape(side: int, curl: float, grasp=None):
    """Vertices of the posed hand in the hand frame."""
    verts, _, weight, local, first = _rest()
    if grasp is None:
        fingers, thumb_curve = _free_hand(verts, curl)
    else:
        fingers, thumb_curve = _held_hand(verts, first, grasp, side > 0)
    at, tangent = _bezier(thumb_curve, local[:, 0] / THUMB_LEN)
    # The nail side of the thumb looks away from what it closes on.
    middle = np.asarray(thumb_curve).mean(axis=0) * [1, 0, 1]
    if grasp is not None:
        middle = np.array([grasp.centre[0], 0.0, grasp.centre[1]])
        away = at - middle
        away[:, 1] = 0.0
    else:
        k = _fist(curl)
        away = np.array([0.0, 0.0, 1.0]) * (1 - k) + np.array([0.25, -0.75, -0.60]) * k
        away = np.broadcast_to(away, at.shape)
    up = away - tangent * (away * tangent).sum(1, keepdims=True)
    up = up / np.maximum(np.linalg.norm(up, axis=1, keepdims=True), 1e-9)
    across = np.cross(tangent, up)
    thumb = at + across * local[:, 1:2] + up * local[:, 2:3]
    out = fingers + (thumb - fingers) * weight[:, None]
    out = _ease(out, 6 + int(34 * _fist(curl)) if grasp is None else 60 if side > 0 else 30)
    if grasp is not None and side > 0:
        out = _lie_flat(out, weight, np.array(grasp.into))
    if grasp is None:
        out = _plug(out, _fist(curl))
        # A hanging hand is slimmer across than one pressed round the gun.
        out = out * [BIG, BIG * (0.91 + 0.06 * _fist(curl)), BIG]
    if side < 0:
        out = out * [1.0, -1.0, 1.0]
    return out


# --- cuff ------------------------------------------------------------------------------------
# Outline of the two rolls, (radius, height towards the fingers): the upper one a little wider. As short as the
# turnaround's (about 42 mm), so that a stretch of blue forearm stays free between the elbow and the glove.
ROLLS = ((0.0290, -0.0400), (0.0360, -0.0426), (0.0416, -0.0420), (0.0449, -0.0380), (0.0459, -0.0328), (0.0450, -0.0272),
         (0.0420, -0.0236), (0.0394, -0.0221), (0.0416, -0.0206), (0.0440, -0.0170), (0.0449, -0.0116), (0.0438, -0.0060),
         (0.0404, -0.0018), (0.0347, 0.0006), (0.0280, 0.0010), (0.0180, 0.0000))
# (ring, SHADE): between the two rolls and where the glove leaves the upper one.
CUFF_SHADE = ((6, 0.25), (7, 0.80), (8, 0.25), (12, 0.35), (13, 0.80), (14, 0.80), (15, 0.80))
CUFF_FLAT = 0.965  # its width across the back of the hand against the other way
CUFF_ON = 0.0030  # the cuff sits this far over the wrist


def cuff_frame(rig, side: int):
    """The cuff sits on the forearm and leans half way into the wrist's bend."""
    _, elbow, wrist, hand = rig.arms[side]
    fore = (wrist - elbow).normalized()
    axis = (fore * 0.56 + hand.col[0].to_3d() * 0.44).normalized()
    return frame_from(wrist, axis, hand.col[2].to_3d())


def cuff_rows(rig, side: int, n: int = 32):
    """The two rolls in the cuff's own frame, and that frame. Where the stock rests on them they give way."""
    a = np.arange(n) * math.tau / n
    frame = np.array(cuff_frame(rig, side))
    # A bent elbow bunches the sleeve: the cuff slides towards the hand and its mouth opens round the crease.
    shoulder, elbow, wrist, _ = rig.arms[side]
    bent = float(_soft((math.degrees((elbow - shoulder).angle(wrist - elbow)) - 30.0) / 40.0))
    slide = CUFF_ON + (0.0 if side in rig.grips else 0.0020 * bent)
    inside = frame[:3, :3].T @ np.array((shoulder - elbow).normalized())
    inside = 0.5 + 0.5 * np.cos(a - math.atan2(inside[1], inside[0]))
    rows = []
    for j, (r, h) in enumerate(ROLLS):
        r, h = r * (1.0 + 0.085 * bent * max(1.0 - j / 7.0, 0.0) * inside), h + slide
        soft = 1.0 + 0.006 * np.sin(2 * a + 0.7) + 0.003 * np.sin(3 * a - 0.5 * (j > 7))
        rows.append(np.stack([np.cos(a) * r * soft * CUFF_FLAT, np.sin(a) * r * soft, np.full(n, h)], -1))
    rows = np.array(rows)
    if side in rig.grips:
        into = np.linalg.inv(np.array(rig.gun)) @ frame
        p = rows.reshape(-1, 3) @ into[:3, :3].T + into[:3, 3]
        for _ in range(3):
            d = gun._shell(np.abs(p) * [1, 0, 0] + p * [0, 1, 1])
            slope = np.stack([(gun._shell(np.abs(p + e) * [1, 0, 0] + (p + e) * [0, 1, 1]) - d) / 5e-4
                              for e in np.eye(3) * 5e-4], -1)
            slope /= np.maximum(np.linalg.norm(slope, axis=1, keepdims=True), 1e-6)
            p = p + slope * np.maximum(0.0012 - d, 0.0)[:, None]
        rows = ((p - into[:3, 3]) @ into[:3, :3]).reshape(rows.shape)
    return rows, frame


def cuff_mesh(rig, side: int):
    """The bare cage as arrays, for previews and checks."""
    rows, m = cuff_rows(rig, side)
    v, n = rows.reshape(-1, 3), rows.shape[1]
    f = [(j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i)
         for j in range(len(rows) - 1) for i in range(n)]
    return v @ m[:3, :3].T + m[:3, 3], np.array(f)


def _shade(obj, amount) -> None:
    """Writes how deep in a groove each vertex lies; the glove's colour is a shade darker there."""
    layer = obj.data.attributes.new(SHADE, "FLOAT", "POINT")
    layer.data.foreach_set("value", np.asarray(amount, dtype=np.float32))


def _shaded(mats) -> None:
    """The cream glove, darkened by SHADE. Cream on cream needs that where one finger ends and the next begins."""
    if "r5_glove" in mats:
        return
    material = M.variant(mats, "r5_glove", "#E9CFB3", rough=0.64, sheen=0.35, kind="grain")
    tree = material.node_tree
    if tree is None or material.name.startswith("R3_Clay"):
        return
    base = tree.nodes["Principled BSDF"].inputs["Base Color"]
    attr = tree.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = SHADE
    mix = tree.nodes.new("ShaderNodeMixRGB")
    mix.inputs["Color2"].default_value = spec.hex_to_linear(SHADE_COLOUR)
    tree.links.new(base.links[0].from_socket, mix.inputs["Color1"])
    tree.links.new(attr.outputs["Fac"], mix.inputs["Fac"])
    tree.links.new(mix.outputs["Color"], base)


@functools.lru_cache(maxsize=1)
def _hand_shade():
    """SHADE of the glove: between the fingers and round the root of the thumb."""
    verts, _, weight, local, _ = _rest()
    fingers = _groove(verts, (FIRST_GAP, *KNUCKLE_GAPS)) * (1.0 - _soft(weight * 3.0))
    thumb = np.clip(4.0 * weight * (1.0 - weight), 0.0, 1.0) ** 1.5 * _soft((local[:, 0] - 0.010) / 0.016)
    return np.maximum(0.7 * fingers, 0.7 * thumb)


def _cuff(mats, rig, side: int, tag: str):
    bm = bmesh.new()
    rows, _ = cuff_rows(rig, side)
    geo.loft(bm, [[Vector(p) for p in row] for row in rows], start=(0.0, 0.0, CUFF_ON - 0.0390), end=(0.0, 0.0, CUFF_ON))
    n = rows.shape[1]
    obj = geo.make_object(f"R5_GloveCuff_{tag}", bm, mats["r5_glove"], cuff_frame(rig, side))
    deep = np.zeros(len(obj.data.vertices))
    for j, amount in CUFF_SHADE:
        deep[j * n:(j + 1) * n] = amount
    _shade(obj, deep)
    return obj


def build(mats: dict, rig) -> list:
    out = []
    _shaded(mats)
    faces = _rest()[1]
    for side, tag in ((1, "L"), (-1, "R")):
        curl = rig.pose.curl_l if side > 0 else rig.pose.curl_r
        verts = shape(side, curl, rig.grips.get(side))
        quads = faces if side > 0 else faces[:, ::-1]
        hand = to_object(f"R5_Hand_{tag}", verts, quads, mats["r5_glove"], rig.arms[side][3])
        _shade(hand, _hand_shade())
        out += [hand, _cuff(mats, rig, side, tag)]
    for obj in out:
        obj["r5"] = 1
    return out
