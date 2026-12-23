"""Low-poly uniform, cuffs and boots. The trunk and both trouser legs are one skin; the sleeves end inside the trunk."""

from __future__ import annotations

import math

import numpy as np

from bust.rig import solve
from parts5 import hands, poses, suit_cage

from .lowpoly_fit import Piece, Source, fit, ring

X, Y = np.array([1.0, 0.0, 0.0]), np.array([0.0, 1.0, 0.0])


def uniform(source: Source, fine: bool) -> list:
    piece = Piece("suit", 0.8)
    half, strip = (7, 1) if fine else (5, 1)
    n = 2 * half
    turn = [math.tau * i / n for i in range(n)]
    levels = (0.336, 0.366, 0.420, 0.507) if fine else (0.350, 0.400, 0.505)
    low = [suit_cage.torso_point(0.2665 + 0.0335 * (0.5 - 0.5 * math.cos(2.0 * a)), a) for a in turn]
    rows = piece.rows([low] + [[suit_cage.torso_point(z, a) for a in turn] for z in levels])
    front, back = piece.co[rows[0][0]], piece.co[rows[0][half]]
    middle = piece.add([(back * (1 - t) + front * t) * [0, 1, 1] - [0, 0, 0.003] for t in np.arange(1, strip + 1) / (strip + 1)])
    rings = (0.244, 0.218, 0.184, 0.148) if fine else (0.230, 0.183, 0.148)  # the last one ends well inside the cuff
    theta = [math.radians(-45.0 + 270.0 * i / half) for i in range(half + 1)]
    theta += [math.radians(225.0 + 90.0 * j / (strip + 1)) for j in range(1, strip + 1)]
    ends = []
    for side in (1, -1):
        above = [rows[0][(side * i) % n] for i in range(half + 1)] + middle
        for j, z in enumerate(rings):
            lift = (0.030, 0.012, 0.0)[min(j, 2)]
            new = piece.add([suit_cage.leg_point(z + lift * (0.5 - 0.5 * math.cos(2.0 * (t + math.pi / 4))) * (k <= half), t) * [side, 1, 1]
                             for k, t in enumerate(theta)])
            piece.band(*((new, above) if side > 0 else (new[::-1], above[::-1])))
            inside = half + (strip + 1) // 2
            piece.cut([above[inside], new[inside]])
            above = new
        ends += new
    centre = [r[0] for r in rows] + [r[half] for r in rows] + middle
    fit(piece, source.tree("R5_Suit", "R5_Belt"), 0.022, 0.12, 5, hold=rows[-1] + ends, flat=centre)
    # Two trouser legs and a jacket: cut under the belt, where the colours change anyway.
    piece.cut([rows[1][0], rows[0][0], *middle[::-1], rows[0][half], rows[1][half]])
    piece.cut(rows[1], True)
    piece.cut([r[half] for r in rows[1:]])
    return [piece]


def sleeves(source: Source, fine: bool) -> list:
    piece, n = Piece("sleeve_L", 0.8), 8 if fine else 6
    places = (-0.012, 0.034, 0.066, 0.083, 0.100, 0.130) if fine else (-0.012, 0.050, 0.086, 0.129)
    # Seen from the hand, 0 is on top and 90 ahead, which turns right about the arm's axis.
    turn = [-math.tau * (i + (0.0 if fine else 0.5)) / n for i in range(n)]
    ids = piece.rows([[suit_cage.arm_point(t, a) for a in turn] for t in places][::-1])
    if np.dot(np.cross(piece.co[ids[1][1]] - piece.co[ids[1][0]], piece.co[ids[2][0]] - piece.co[ids[1][0]]),
              piece.co[ids[1][0]] - np.mean([piece.co[i] for i in ids[1]], 0)) < 0.0:
        piece.faces = [f[::-1] for f in piece.faces]
    piece.cut([r[n // 2] for r in ids])
    fit(piece, source.tree("R5_Suit"), 0.012, 0.15, 4, hold=ids[0] + ids[-1])
    if not fine:  # the end inside the coarser cuff is widened until no corner of the cuff looks past it
        centre = np.mean([piece.co[i] for i in ids[0]], 0)
        for i in ids[0]:
            piece.co[i] = (piece.co[i] - centre) * 1.10 + centre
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
    for row, z in zip(rows, (0.1275, 0.1620)):
        row[:, 2] = z
    ids = _capped(piece, rows)
    grow = math.sqrt((math.tau / n) / math.sin(math.tau / n))
    for i in (v for row in ids for v in row):
        piece.co[i] = np.r_[(piece.co[i][:2] - centre[:2]) * grow + centre[:2], piece.co[i][2]]
    return [piece, piece.mirrored("cuff_R")]


def _outline(points: np.ndarray, n: int) -> np.ndarray:
    """n points round a sole, evenly spaced along its outline but closer where it bends, first one at the toe."""
    from scipy.spatial import ConvexHull

    flat = points[ConvexHull(points[:, :2]).vertices][:, :2]
    flat = np.roll(flat, -int(flat[:, 1].argmin()), axis=0)
    loop = np.vstack([flat, flat[:1]])
    way = np.linalg.norm(np.diff(loop, axis=0), axis=1)
    angle = np.unwrap(np.arctan2(*np.diff(loop, axis=0).T[::-1]))
    pace = way / way.sum() + 0.75 * np.abs(np.diff(angle, append=angle[0] + math.tau)) / math.tau
    along = np.r_[0.0, np.cumsum(pace)]
    at = np.arange(n) / n * along[-1]
    return np.c_[np.interp(at, along, loop[:, 0]), np.interp(at, along, loop[:, 1])]


def boots(source: Source, fine: bool) -> list:
    n = 12 if fine else 8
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
    profile = ((0.0405, -0.0415), (0.0456, -0.0270), (0.0405, -0.0005)) if fine else ((0.0440, -0.0400), (0.0425, -0.0020))
    piece, a, rows = Piece("glovecuff_L", 0.8), np.arange(n) * math.tau / n, []
    for radius, z in profile:
        local = np.c_[np.cos(a) * radius * grow, np.sin(a) * radius * grow, np.full(n, z)]
        rows.append(local @ m[:3, :3].T + m[:3, 3])
    _capped(piece, rows)
    return [piece, piece.mirrored("glovecuff_R")]
