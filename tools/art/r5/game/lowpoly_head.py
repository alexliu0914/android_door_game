"""Low-poly helmet, ear cups, face, collar and cape. Each builder returns pieces; fine means the Standard model."""

from __future__ import annotations

import math

import numpy as np

from bust.rig import solve
from parts5 import cape as high_cape
from parts5 import poses

from .lowpoly_fit import Piece, Source, fit, inward, ring, shoot, unit

CENTRE = np.array([0.0, 0.004, 0.668])  # of the helmet's shell, a little below its own so the rings end under the ear cups
HEAD = np.array([0.0, -0.020, 0.655])
EAR = np.array([0.0, 0.004, 0.655])


def _spoke(phi: float, theta: float) -> np.ndarray:
    """phi: angle from the axis through both ears; theta: 0 ahead, 90 up, 180 back."""
    p, t = math.radians(phi), math.radians(theta)
    return np.array([math.cos(p), -math.sin(p) * math.cos(t), math.sin(p) * math.sin(t)])


def _shell(tree, phi: float, theta: float, side: int):
    way = _spoke(phi, theta) * [side, 1, 1]
    spot = shoot(tree, CENTRE + way * 0.30, -way, 0.30)
    return spot if spot is not None and np.linalg.norm(spot - CENTRE) > 0.135 else None


def _span(tree, phi: float) -> tuple[float, float]:
    """Where a ring of the shell starts at the face opening and where it ends at the neck."""
    out = []
    for step in (-0.5, 0.5):
        theta = 100.0
        while abs(theta - 100.0) < 150.0 and _shell(tree, phi, theta + step, 1) is not None:
            theta += step
        out.append(theta)
    return out[0], out[1]


def _stripe_edge(source: Source, theta: float) -> np.ndarray:
    """The outer edge of the cream stripe in direction theta, on its left side."""
    co = source.points("R5_HelmetStripe") - CENTRE
    angle = np.degrees(np.arctan2(co[:, 2], -co[:, 1])) % 360.0
    near = co[(np.abs(angle - theta) < 2.5) & (co[:, 0] > 0.030)]
    width = near[:, 0].max()
    edge = near[near[:, 0] > width - 0.0015]
    reach = np.hypot(edge[:, 1], edge[:, 2]).max()
    t = math.radians(theta)
    return CENTRE + [width, -reach * math.cos(t), reach * math.sin(t)]


def helmet(source: Source, fine: bool) -> list:
    """Rings round the axis through the ears. The stripe is a strip of its own between two seams, so its edge stays
    sharp in the smallest texture; the pole of the rings lies under the ear cups and is left out."""
    tree, piece = source.tree("helmet"), Piece("helmet", 1.35)
    # Short first steps: the brim is a roll that stands proud of the shell.
    share = np.r_[0.0, 0.035, np.linspace(0.095, 1.0, 12)] if fine else np.r_[0.0, np.linspace(0.065, 1.0, 8)]
    span = _span(tree, 75.0)
    edge = np.array([_stripe_edge(source, float(np.clip(t, span[0] + 1.5, span[1] - 1.5))) for t in span[0] + (span[1] - span[0]) * share])
    left, right = piece.add(edge), piece.add(edge * [-1, 1, 1])
    a, b = _span(tree, 90.0)
    middle = piece.add([_shell(tree, 90.0, t, 1) * [0, 1, 1] for t in a + (b - a) * share])
    piece.band(left, middle, False)
    piece.band(middle, right, False)
    border, fixed = {}, []
    for side, inner in ((1, left), (-1, right)):
        border[side], ear = _side(piece, tree, side, inner, share, fine)
        fixed += ear
        piece.cut(inner)
    fit(piece, tree, 0.016, 0.10, 4, flat=middle, hold=fixed)
    # Once round the shell's edge: over the face, down in front of the left ear, along the neck and back.
    _lining(piece, source, 0.017 if fine else 0.040, border[-1] + middle[-1:] + border[1][::-1] + middle[:1])
    return [piece]


def _side(piece: Piece, tree, side: int, inner: list, share, fine: bool) -> tuple[list, list]:
    """The rings of one half: over the crown from the brim to the neck, the last one on under the ear and up to the brim
    again, and a circle hidden by the ear cup. Returns the shell's edge from the brim to the neck, and that circle."""
    rows = [inner]
    for phi in (57.0, 40.0) if fine else (60.0, 42.0):
        a, b = _span(tree, phi)
        rows.append(piece.add([_shell(tree, phi, t, side) for t in a + (b - a) * share]))
    thetas = list(a + (b - a) * share)
    under = (-108.0, -48.0, -4.0) if fine else (-92.0, -20.0)
    low = []
    for theta in under:
        phi = 40.0
        while _shell(tree, phi, theta, 1) is None:
            phi -= 0.5
        low.append(_shell(tree, phi - 0.5, theta, side))
    outer = rows[-1] + piece.add(low)
    ear = []
    for theta in [*thetas, *under]:
        t = math.radians(theta)
        at = EAR + [0.0, -math.cos(t) * 0.063, math.sin(t) * 0.063]
        ear.append(inward(tree, at, [side, 0, 0], 0.3))
    ear = piece.add(ear)
    for a, b, closed in [(a, b, False) for a, b in zip(rows, rows[1:])] + [(outer, ear, True)]:
        piece.band(*((b, a) if side > 0 else (a, b)), closed)
    return [r[0] for r in rows] + outer[: len(rows[0]) - 1 : -1] + [r[-1] for r in rows[::-1]], ear


def _lining(piece: Piece, source: Source, depth: float, loop: list) -> None:
    """From the shell's edge inwards to the skin and the hair, so nobody looks up into a hollow helmet. depth: how
    far under the skin it goes on, more where the face below it has longer flat sides."""
    skin = source.tree("face")
    inner = []
    for i in loop:
        p = piece.co[i]
        aim = HEAD * [0, 1, 0] + [0, 0, p[2] + (0.010 if p[1] < -0.1 else 0.004)]
        spot = shoot(skin, p + unit(aim - p) * 0.004, unit(aim - p), 0.2)
        inner.append(aim if spot is None else spot + unit(aim - p) * depth)
    ids = piece.add(inner)
    piece.band(loop, ids)
    piece.cut(loop, True, hard=True)


def ears(source: Source, fine: bool) -> list:
    """A disc with a bevel. Its middle is one flat polygon: the rings on it are in the normal map."""
    piece, n = Piece("ear_L", 1.0), 12 if fine else 8
    grow = math.sqrt((math.tau / n) / math.sin(math.tau / n))
    turn = np.arange(n) * math.tau / n + math.pi / 2
    profile = ((0.0655, 0.1360), (0.0708, 0.1705), (0.0600, 0.1800), (0.0480, 0.2010)) if fine else \
        ((0.0655, 0.1360), (0.0670, 0.1770), (0.0480, 0.2010))
    ids = piece.rows([[EAR + [x, math.cos(a) * radius * grow, math.sin(a) * radius * grow] for a in turn] for radius, x in profile])
    piece.cap(ids[-1], False)
    piece.cut([r[0] for r in ids])
    return [piece, piece.mirrored("ear_R")]


def face(source: Source, fine: bool) -> list:
    """The face as one smooth patch, and the hair under the helmet's back as another that runs into it."""
    tree = source.tree("face")
    levels = (42.0, 20.0, 2.0, -13.0, -34.0, -56.0) if fine else (42.0, 8.0, -20.0, -52.0)
    turns = np.radians((-100, -72, -46, -22, 0, 22, 46, 72, 100) if fine else (-100, -62, -30, 0, 30, 62, 100))
    piece = Piece("face", 1.5)

    def row(level: float, angles) -> list:
        e = math.radians(level)
        return [inward(tree, HEAD, [math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)], 0.25) for a in angles]

    def neck(angles) -> list:
        return [np.array([math.sin(a) * 0.050, -math.cos(a) * 0.050, 0.529]) for a in angles]

    ids = piece.rows([neck(turns)] + [row(v, turns) for v in levels[::-1]], False)
    fit(piece, tree, 0.012, 0.10, 4, flat=[r[len(turns) // 2] for r in ids], hold=ids[0] + ids[-1])
    if fine:
        piece.co[ids[3][len(turns) // 2]] = row(-13.0, [0.0])[0]  # the tip of the nose
    hair = Piece("face", 0.8)
    turns = np.radians(np.linspace(100.0, 260.0, 8 if fine else 6))
    low = (levels[-1], levels[-2], levels[-3]) if fine else (levels[-1], levels[-2])
    hair_ids = hair.rows([neck(turns)] + [row(v, turns) for v in low], False)
    ends = [r[k] for r in hair_ids for k in (0, -1)]
    for mine, theirs in zip(hair_ids, ids):  # both patches meet on the same points, so nobody looks in between them
        hair.co[mine[0]], hair.co[mine[-1]] = piece.co[theirs[-1]], piece.co[theirs[0]]
    fit(hair, tree, 0.012, 0.15, 3, hold=hair_ids[0] + ends)
    return [piece, hair]


def collar(source: Source, fine: bool) -> list:
    piece, tree = Piece("collar", 0.8), source.tree("R5_Collar")
    angles = np.arange(0, 360, 30) - 90.0 if fine else np.arange(0, 360, 60) - 60.0  # Lite: no corner at the nape
    x, y = np.array([1.0, 0, 0]), np.array([0, 1.0, 0])
    rows = [ring(tree, (0, 0, z), x, y, angles, 0.12) for z in (0.500, 0.549)]
    rows = [r * [1.04, 1.04, 1.0] for r in rows]
    rows.append(rows[1] * [0.72, 0.72, 1.0] + [0, 0, 0.004])
    ids = piece.rows(rows)
    piece.cut([r[len(angles) // 2] for r in ids])
    fit(piece, tree, 0.012, 0.3, 2, hold=ids[0] + ids[2])
    return [piece]


def cape(source: Source, fine: bool) -> list:
    """The upper face, the thick hem and the lower face near it: whoever looks up under the cape sees cloth, not a hole."""
    rig = solve(poses.A_POSE)
    angles = high_cape._angles()
    points, thick = high_cape._shape(rig, angles)
    normals = high_cape._normals(points)
    half = (8, 26, 45, 64, 86, 108, 130, 150, 167, 180) if fine else (8, 32, 64, 90, 115, 148, 180)
    wanted = np.array([*half, *(360 - v for v in half[-2::-1])], float)
    column = [int(np.abs(angles - w).argmin()) for w in wanted]
    last = len(points) - 1

    def row(j: int, sign: int) -> np.ndarray:
        return (points[j] + sign * normals[j] * thick[0 if sign > 0 else 1][j][:, None])[column]

    # The neck edge is drawn into the collar, so there is no gap to look through.
    neck = row(1, 1)
    neck = np.c_[unit(neck[:, :2]) * (0.0735 if fine else 0.0665), neck[:, 2] + 0.002]
    # The cape is a bell: its shoulder is where the profile is furthest from the straight line between neck and hem.
    along = unit(points[last] - points[1])
    off = points - points[1]
    away = np.linalg.norm(off - np.einsum("jik,ik->ji", off, along)[..., None] * along, axis=-1).mean(1)
    rows = [row(last, -1), row(last - 1, 1), row(int(away.argmax()), 1), neck]
    # Standard's finer hem dips between the rows; without the distance the lower face came through the upper one there.
    inner = row(5, -1) - normals[5][column] * (0.009 if fine else 0.004)
    front = (np.minimum(wanted, 360.0 - wanted) < 50.0)[:, None]  # there one can look in over the collar
    rows = [np.where(front, neck * [0.96, 0.96, 1.0] - [0.0, 0.0, 0.008], inner), *rows]
    piece = Piece("cape", 1.35)
    ids = [piece.add(r) for r in rows]
    for a, b in zip(ids, ids[1:]):
        piece.band(a, b, False)
    for k in (0, -1):  # the front corners' own thickness
        side = [r[k] for r in ids]
        piece.face(*(side[::-1] if k == 0 else side))
        piece.cut(side, True)
    piece.cut(ids[1])
    piece.cut([r[len(wanted) // 2] for r in ids[:2]])
    fit(piece, source.tree("R5_Cape"), 0.010, 0.25, 4, hold=ids[0] + ids[-1], flat=[r[len(wanted) // 2] for r in ids])
    return [piece]
