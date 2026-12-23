"""Low-poly uniform, cuffs and boots. The trunk and both trouser legs are one skin; the sleeves end inside the trunk."""

from __future__ import annotations

import math

import numpy as np

from bust.rig import solve
from parts5 import hands, poses, suit_cage

from .lowpoly_fit import Piece, Source, fit, ring, sparse, unit

CUFF_TOP = 0.1620  # height of the trouser cuffs' flat upper side
HEM = 0.84  # width of the trousers there, against the cuff's; the same for the sleeves in the gloves
# Radius and height of the glove cuffs' rings in the cuff's own frame, from the sleeve to the hand; the key means fine.
CUFF = {True: ((0.0405, -0.0415), (0.0456, -0.0270), (0.0405, -0.0005)), False: ((0.0440, -0.0400), (0.0425, -0.0020))}

X, Y = np.array([1.0, 0.0, 0.0]), np.array([0.0, 1.0, 0.0])


def uniform(source: Source, fine: bool) -> list:
    piece = Piece("suit", 1.0)
    half, strip = (7, 1) if fine else (5, 1)
    n = 2 * half
    turn = [math.tau * i / n for i in range(n)]
    levels = (0.336, 0.366, 0.420, 0.507) if fine else (0.350, 0.400, 0.505)
    low = [suit_cage.torso_point(0.2665 + 0.0335 * (0.5 - 0.5 * math.cos(2.0 * a)), a) for a in turn]
    rows = piece.rows([low] + [[suit_cage.torso_point(z, a) for a in turn] for z in levels])
    front, back = piece.co[rows[0][0]], piece.co[rows[0][half]]
    middle = piece.add([(back * (1 - t) + front * t) * [0, 1, 1] - [0, 0, 0.003] for t in np.arange(1, strip + 1) / (strip + 1)])
    rings = (0.244, 0.224, 0.206, 0.188) if fine else (0.240, 0.215, 0.190)  # three round the knee, so a drawn-up leg stays full
    theta = [math.radians(-45.0 + 270.0 * i / half) for i in range(half + 1)]
    theta += [math.radians(225.0 + 90.0 * j / (strip + 1)) for j in range(1, strip + 1)]
    ends, cuff = [], source.points("cuff_L")
    at, reach = (cuff.max(0) + cuff.min(0)) * 0.5, (cuff.max(0) - cuff.min(0)) * 0.5 * HEM
    hem = np.c_[at[0] + np.sin(theta) * reach[0], at[1] - np.cos(theta) * reach[1], np.full(len(theta), CUFF_TOP - 0.003)]
    for side, tag in ((1, "L"), (-1, "R")):
        above = [rows[0][(side * i) % n] for i in range(half + 1)] + middle
        leg = [[suit_cage.leg_point(z + lift * (0.5 - 0.5 * math.cos(2.0 * (t + math.pi / 4))) * (k <= half), t) for k, t in enumerate(theta)]
               for z, lift in zip(rings, (0.030, 0.014, 0.004, 0.0) if fine else (0.030, 0.012, 0.0))]
        for j, row in enumerate([*leg, hem]):
            new = piece.add(np.array(row) * [side, 1, 1])
            piece.band(*((new, above) if side > 0 else (new[::-1], above[::-1])))
            inside = half + (strip + 1) // 2
            piece.cut([above[inside], new[inside]])
            above = new
            if j == len(leg) - 1:
                piece.hung[f"bag_{tag}"] = new
        # The trousers end just under the cuff's flat top and move with it. So all that ever shows of the border is where the
        # cloth meets that flat top or passes over its rim, and never two walls that cut each other into teeth.
        piece.hung[f"cuff_{tag}"] = new
        ends += new
    centre = [r[0] for r in rows] + [r[half] for r in rows] + middle
    built = np.array(piece.co)
    fit(piece, source.tree("R5_Suit", "R5_Belt"), 0.022, 0.12, 5, hold=rows[-1] + ends, flat=centre)
    # The high-poly's sleeves draw the trunk's sides far into the arms, and a raised arm would let their corners out.
    for i in np.where((np.abs(built[:, 0]) > 0.05) & (built[:, 2] > 0.38))[0]:
        side, most = np.sign(built[i, 0]), abs(built[i, 0]) + 0.012
        piece.co[i] = np.r_[side * min(side * piece.co[i][0], most), piece.co[i][1:]]
    # Two trouser legs and a jacket: cut under the belt, where the colours change anyway.
    piece.cut([rows[1][0], rows[0][0], *middle[::-1], rows[0][half], rows[1][half]])
    piece.cut(rows[1], True)
    piece.cut([r[half] for r in rows[1:]])
    return [piece]


def sleeves(source: Source, fine: bool) -> list:
    piece, n = Piece("sleeve_L", 0.8), 8 if fine else 6
    places = (-0.012, 0.034, 0.062, 0.081) if fine else (-0.012, 0.046, 0.080)
    # Seen from the hand, 0 is on top and 90 ahead, which turns right about the arm's axis.
    turn = [-math.tau * (i + (0.0 if fine else 0.5)) / n for i in range(n)]
    # Like the trousers the sleeve ends just inside the flat end of the glove's cuff and moves with it.
    m, (radius, end) = np.array(hands.cuff_frame(solve(poses.A_POSE), 1)), CUFF[fine][0]
    hem = (np.array([suit_cage.arm_point(0.104, a) for a in turn]) - m[:3, 3]) @ m[:3, :3]
    hem = np.c_[unit(hem[:, :2]) * radius * HEM, np.full(n, end + 0.003)] @ m[:3, :3].T + m[:3, 3]
    ids = piece.rows([hem] + [[suit_cage.arm_point(t, a) for a in turn] for t in places][::-1])
    piece.hung = {"glovecuff_L": ids[0], "wrist_L": ids[1]}
    if np.dot(np.cross(piece.co[ids[1][1]] - piece.co[ids[1][0]], piece.co[ids[2][0]] - piece.co[ids[1][0]]),
              piece.co[ids[1][0]] - np.mean([piece.co[i] for i in ids[1]], 0)) < 0.0:
        piece.faces = [f[::-1] for f in piece.faces]
    piece.cut([r[n // 2] for r in ids])
    fit(piece, source.tree("R5_Suit"), 0.012, 0.15, 4, hold=ids[0] + ids[-1])
    return [piece, piece.mirrored("sleeve_R")]


def _capped(piece: Piece, rows: list) -> list:
    """A drum: what goes through a cuff pierces its two flat ends, so no bend of ankle or wrist opens a gap."""
    ids = piece.rows(rows)
    piece.cap(ids[0][::-1])
    piece.cap(ids[-1])
    piece.cut(ids[0], True)
    piece.cut([r[len(ids[0]) // 2] for r in ids])
    return ids


def trouser_cuffs(source: Source, fine: bool) -> list:
    piece, tree, n = Piece("cuff_L", 0.8), source.tree("cuff_L"), 12 if fine else 8
    co = source.points("cuff_L")
    centre = (co.min(0) + co.max(0)) * 0.5
    rows = [ring(tree, (*centre[:2], z), X, Y, np.arange(n) * 360.0 / n, 0.12) for z in (0.133, 0.157)]
    for row, z in zip(rows, (0.1275, CUFF_TOP)):
        row[:, 2] = z
    ids = _capped(piece, rows)
    grow = math.sqrt((math.tau / n) / math.sin(math.tau / n))
    for i in (v for row in ids for v in row):
        piece.co[i] = np.r_[(piece.co[i][:2] - centre[:2]) * grow + centre[:2], piece.co[i][2]]
    return [piece, piece.mirrored("cuff_R")]


def _outline(points: np.ndarray, n: int) -> np.ndarray:
    """The n corners that keep closest to the outline of a sole, first one at the toe."""
    from scipy.spatial import ConvexHull

    flat = points[ConvexHull(points[:, :2]).vertices][:, :2]
    flat = np.roll(flat, -int(flat[:, 1].argmin()), axis=0)
    loop = np.vstack([flat, flat[:1]])
    along = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(loop, axis=0), axis=1))]
    at = np.linspace(0.0, along[-1], 160)
    even = np.c_[np.interp(at, along, loop[:, 0]), np.interp(at, along, loop[:, 1])]
    return even[sparse(even[:, None], n)[:-1]]


def boots(source: Source, fine: bool) -> list:
    n = 14 if fine else 8
    outline = _outline(source.points("R5_Sole_L"), n)
    middle = outline.mean(0)

    def flat(z: float, size: float = 1.0) -> np.ndarray:
        return np.c_[(outline - middle) * size * 1.012 + middle, np.full(n, z)]

    sole = Piece("sole_L", 0.8)
    if fine:
        ids = sole.rows([flat(0.0, 0.965), flat(0.034), flat(0.0385, 0.82)])
    else:
        ids = sole.rows([flat(0.0, 0.96), flat(0.036)])
    sole.cap(ids[0][::-1])
    sole.cut(ids[0], True, hard=True)
    sole.cut([r[n // 2] for r in ids])
    boot, tree = Piece("boot_L", 0.9), source.tree("boot_L")
    ankle = np.array([0.090, 0.014])
    # Height, how far the middle has moved from the sole's to the ankle, and where the rays aim.
    levels = ((0.064, 0.20), (0.087, 0.30), (0.100, 0.75), (0.150, 1.0)) if fine else ((0.081, 0.25), (0.101, 0.75), (0.146, 1.0))
    rows = [] if fine else [flat(0.036)]  # Lite has no ledge where the boot stands on its sole
    for z, t in (((0.046, 0.0),) if fine else ()) + levels:
        at = np.array([*(middle * (1 - t) + ankle * t), z])
        spokes = (outline - middle) / np.linalg.norm(outline - middle, axis=1)[:, None]
        even = np.c_[np.cos(turn := np.linspace(0, math.tau, n, False) + math.atan2(*spokes[0][::-1])), np.sin(turn)]
        spokes = spokes * (1 - t) + even * t
        rows.append(np.array([ring(tree, at, [*s, 0.0], Y, [0.0], 0.16)[0] for s in spokes]))
    if fine:
        rows[0] = rows[0] * [1, 1, 0] + [0, 0, 0.036]
    ids = boot.rows(rows)
    boot.cut([r[n // 2] for r in ids])
    fit(boot, tree, 0.012, 0.12, 4, hold=ids[0] + ids[-1])
    return [sole, sole.mirrored("sole_R"), boot, boot.mirrored("boot_R")]


def glove_cuffs(source: Source, fine: bool) -> list:
    """The two rolls of the cuff are one barrel here; the groove between them is in the normal map."""
    n = 10 if fine else 8
    m = np.array(hands.cuff_frame(solve(poses.A_POSE), 1))
    grow = math.sqrt((math.tau / n) / math.sin(math.tau / n))
    piece, a, rows = Piece("glovecuff_L", 0.8), np.arange(n) * math.tau / n, []
    for radius, z in CUFF[fine]:
        local = np.c_[np.cos(a) * radius * grow, np.sin(a) * radius * grow, np.full(n, z)]
        rows.append(local @ m[:3, :3].T + m[:3, 3])
    _capped(piece, rows)
    return [piece, piece.mirrored("glovecuff_R")]
