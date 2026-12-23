"""Low-poly helmet, ear cups, face, collar and cape. Each builder returns pieces; fine means the Standard model."""

from __future__ import annotations

import math

import numpy as np

from mathutils.bvhtree import BVHTree

from bust.rig import solve
from parts5 import cape as high_cape
from parts5 import poses

from .lowpoly_fit import Piece, Source, fit, inward, ring, shoot, sparse, unit

CENTRE = np.array([0.0, 0.004, 0.668])  # of the helmet's shell, a little below its own so the rings end under the ear cups
HEAD = np.array([0.0, -0.020, 0.655])
EAR = np.array([0.0, 0.004, 0.655])
ROLL_END = 0.118  # further out the brim's roll turns down in front of the ear, and a section across it means nothing
BRIM = {True: (-75.0, -20.0, 40.0, 100.0), False: (-45.0, 35.0, 100.0)}  # degrees round the brim's roll, 0 ahead, 90 up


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


def _brim(source: Source, x: float, fine: bool) -> list:
    """Points round the brim's roll above the face at that distance from the middle, from its under side over the front to
    the crease where it meets the shell. A brim of one edge looked like folded paper."""
    rim, tree = source.points("R5_HelmetRim"), source.tree("helmet")
    near = rim[(np.abs(np.abs(rim[:, 0]) - abs(x)) < 0.004) & (rim[:, 1] < -0.03)]
    middle = (near.min(0) + near.max(0)) * 0.5
    return list(ring(tree, [x, *middle[1:]], [0, -1, 0], [0, 0, 1], BRIM[fine], 0.04))


def _angle(p: np.ndarray) -> float:
    """theta of a point, as _spoke counts it."""
    return math.degrees(math.atan2(p[2] - CENTRE[2], CENTRE[1] - p[1]))


def helmet(source: Source, fine: bool) -> list:
    """Rings round the axis through the ears. The stripe is a strip of its own between two seams, so its edge stays
    sharp in the smallest texture; the pole of the rings lies under the ear cups and is left out."""
    tree, piece = source.tree("helmet"), Piece("helmet", 1.2)
    share = np.linspace(0.0, 1.0, 13 if fine else 9)[1:]
    end = _span(tree, 75.0)[1] - 1.5
    edge = _brim(source, 0.0440, fine)
    start = _angle(edge[-1])
    edge = np.array(edge + [_stripe_edge(source, t) for t in start + (end - start) * share])
    left, right = piece.add(edge), piece.add(edge * [-1, 1, 1])
    middle = _brim(source, 0.0, fine)
    a, b = _angle(middle[-1]), _span(tree, 90.0)[1]
    middle = piece.add(middle + [_shell(tree, 90.0, t, 1) * [0, 1, 1] for t in a + (b - a) * share])
    piece.band(left, middle, False)
    piece.band(middle, right, False)
    border, fixed = {}, []
    for side, inner in ((1, left), (-1, right)):
        border[side], ear = _side(piece, source, side, inner, share, fine)
        fixed += ear
        piece.cut(inner)
    fit(piece, tree, 0.016, 0.10, 4, flat=middle, hold=fixed)
    # Once round the shell's edge: over the face, down in front of the left ear, along the neck and back.
    _lining(piece, source, 0.017 if fine else 0.040, border[-1] + middle[-1:] + border[1][::-1] + middle[:1])
    return [piece]


def _side(piece: Piece, source: Source, side: int, inner: list, share, fine: bool) -> tuple[list, list]:
    """The rings of one half: over the crown from the brim to the neck, the last one on under the ear and up to the brim
    again, and a circle hidden by the ear cup. Returns the shell's edge from the brim to the neck, and that circle."""
    rows, tree = [inner], source.tree("helmet")
    for phi in (57.0, 40.0) if fine else (60.0, 42.0):
        a, b = _span(tree, phi)
        x = min(abs(float(_shell(tree, phi, a, 1)[0])), ROLL_END)
        brim = _brim(source, side * x, fine)
        a = _angle(brim[-1])
        thetas = a + (b - a) * share
        rows.append(piece.add(brim + [_shell(tree, phi, t, side) for t in thetas]))
    under = (-108.0, -48.0, -4.0) if fine else (-100.0, -45.0)
    low = []
    for theta in under:
        phi = 40.0
        while _shell(tree, phi, theta, 1) is None:
            phi -= 0.5
        low.append(_shell(tree, phi - 0.5, theta, side))
    outer = rows[-1] + piece.add(low)
    ear = []
    for theta in [a, *thetas, *under] + ([(a + under[-1]) * 0.5] if fine else []):
        t = math.radians(theta)
        at = EAR + [0.0, -math.cos(t) * 0.063, math.sin(t) * 0.063]
        ear.append(inward(tree, at, [side, 0, 0], 0.3))
    ear = piece.add(ear)
    # The roll runs out under the ear cup: into one point, or with its under side into a second one below that.
    roll, ear = ([ear[-1]] * 2 + [ear[0]] * 2, ear[:-1]) if fine else ([ear[0]] * len(brim), ear)
    for a, b, closed in [(a, b, False) for a, b in zip(rows, rows[1:])] + [(outer, roll + ear[1:], True)]:
        piece.band(*((b, a) if side > 0 else (a, b)), closed)
    return [r[0] for r in rows] + outer[: len(rows[0]) - 1 : -1] + [r[-1] for r in rows[::-1]], sorted({*roll, *ear})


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
    levels = (42.0, 20.0, 4.0, -13.0, -27.0, -41.0, -58.0) if fine else (42.0, 8.0, -20.0, -52.0)
    turns = np.radians((-104, -82, -61, -40, -19, 0, 19, 40, 61, 82, 104) if fine else (-100, -62, -30, 0, 30, 62, 100))
    piece = Piece("face", 1.5)

    def row(level: float, angles) -> list:
        e = math.radians(level)
        return [inward(tree, HEAD, [math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)], 0.25) for a in angles]

    def neck(angles) -> list:
        return [np.array([math.sin(a) * 0.050, -math.cos(a) * 0.050, 0.529]) for a in angles]

    ids = piece.rows([neck(turns)] + [row(v, turns) for v in levels[::-1]], False)
    fit(piece, tree, 0.012, 0.10, 4, flat=[r[len(turns) // 2] for r in ids], hold=ids[0] + ids[-1])
    if fine:
        piece.co[ids[4][len(turns) // 2]] = row(-13.0, [0.0])[0]  # the tip of the nose
    hair = Piece("face", 0.8)
    turns = np.radians(np.linspace(104.0 if fine else 100.0, 256.0 if fine else 260.0, 8 if fine else 6))
    low = levels[-1:-5:-1] if fine else (levels[-1], levels[-2])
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
    # The button is the only thing on the collar that stands out; as a mere picture it was a dull dot, cut by the uniform.
    button, co, n = Piece("button", 1.6), source.points("button"), 8 if fine else 6
    low, high = co.min(0), co.max(0)
    middle, radius = (low + high) * 0.5, (high[2] - low[2]) * 0.5
    turn = np.arange(n) * math.tau / n + math.pi / 2
    rim = button.add([middle + [math.cos(a) * radius, 0.35 * (high[1] - low[1]), math.sin(a) * radius] for a in turn])
    top = button.add([[middle[0], low[1], middle[2]]])[0]
    for i in range(n):
        button.face(rim[i], rim[(i + 1) % n], top)
    return [piece, button]


def cape(source: Source, fine: bool) -> list:
    """The upper face, the thick hem and the lower face near it: whoever looks up under the cape sees cloth, not a hole."""
    rig = solve(poses.A_POSE)
    angles = high_cape._angles()
    points, thick = high_cape._shape(rig, angles)
    normals = high_cape._normals(points)
    up, last = points + normals * thick[0][..., None], len(points) - 1
    # The columns that keep closest to the hem, the shoulder and the under side; the same ones on both halves.
    count = len(angles) // 2 + 1
    bundle = np.stack([up[last - 1], up[last - 7], points[last] - normals[last] * thick[1][last][:, None]], 1)[:count]
    column = sparse(bundle, 11 if fine else 6)
    column += [len(angles) - 1 - k for k in column[-2::-1]]
    wanted = angles[column]

    def row(j: int, sign: int) -> np.ndarray:
        return (points[j] + sign * normals[j] * thick[0 if sign > 0 else 1][j][:, None])[column]

    # The neck edge is drawn into the collar, so there is no gap to look through. In front it lies on the collar instead:
    # there cape and collar are almost parallel, and one cut the other in steps along the open V.
    neck, side = row(1, 1), np.minimum(wanted, 360.0 - wanted)
    reach, ahead = np.linalg.norm(neck[:, :2], axis=1), np.clip((78.0 - side) / 22.0, 0.0, 1.0)
    band = collar(source, fine)[0]
    cloth = BVHTree.FromPolygons(np.array(band.co).tolist(), band.triangles().tolist(), all_triangles=True)
    for i, (way, z) in enumerate(zip(unit(neck[:, :2]), neck[:, 2] + 0.002)):
        spot = shoot(cloth, [*(way * 0.12), z], [*-way, 0.0], 0.12)
        reach[i] -= 0.003
        if spot is not None:  # close to it, or one could look in under the edge
            reach[i] = min(reach[i], np.linalg.norm(spot[:2]) + 0.0015)
    reach = reach * ahead + (0.0735 if fine else 0.0665) * (1.0 - ahead)
    neck = np.c_[unit(neck[:, :2]) * reach[:, None], neck[:, 2] + 0.002]
    # The cape is a bell that ends in a roll: its rows sit where the profile bends most.
    rows = [row(last, -1), *(row(j, 1) for j in ((17, 12, 6) if fine else (17, 9))), neck]
    # The hem dips between the rows; without the distance the lower face came through the upper one there.
    inner = row(5, -1) - normals[5][column] * (0.012 if fine else 0.009)
    ahead = np.clip((92.0 - side) / 10.0, 0.0, 1.0)[:, None]  # there one can look in over the collar, so the lower face starts right at the edge
    below = neck * [0.985, 0.985, 1.0]
    below[:, 2] -= 0.002 + (0.012 if fine else 0.006) * np.clip(side / 20.0 - 1.0, 0.0, 1.0)
    rows = [ahead * below + (1.0 - ahead) * inner, *rows]
    piece = Piece("cape", 1.2)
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
