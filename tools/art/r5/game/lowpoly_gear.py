"""Low-poly pack, thigh pockets and gun."""

from __future__ import annotations

import math

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from parts5 import pack as high
from parts5.gun import px

from . import clips, weights
from . import skeleton as sk
from .lowpoly_fit import Piece, Source, bound, fit, shoot, unit

POCKET_RISE = 0.0060  # of the 16 mm that the high-poly pockets stand off the trousers


# --- pack ------------------------------------------------------------------------------------
def _rounded(hw: float, hh: float, r: float, corner: int) -> list:
    """A rounded rectangle that turns left, corner points per corner, starting at the lower right one."""
    out = []
    for k, (sx, sz) in enumerate(((1, -1), (1, 1), (-1, 1), (-1, -1))):
        for j in range(corner):
            a = math.radians(-90.0 + 90.0 * k + 90.0 * j / max(corner - 1, 1))
            out.append((sx * (hw - r) + math.cos(a) * r, sz * (hh - r) + math.sin(a) * r))
    return out


def _box(piece: Piece, lo, hi, skip: str = "", place=None) -> None:
    """An axis-aligned box without the faces named in skip (x X y Y z Z, capitals at the high end)."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    pts = [np.array([(lo, hi)[i][0], (lo, hi)[j][1], (lo, hi)[k][2]]) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    ids = piece.add(pts if place is None else [place(p) for p in pts])
    sides = {"x": (0, 1, 3, 2), "X": (4, 6, 7, 5), "y": (0, 4, 5, 1), "Y": (2, 3, 7, 6), "z": (0, 2, 6, 4), "Z": (1, 5, 7, 3)}
    for name, quad in sides.items():
        if name not in skip:
            piece.face(*(ids[i] for i in quad))


def pack(source: Source, fine: bool) -> list:
    """A wedge with rounded edges that closes with level strips, so its back keeps the high-poly's round belly."""
    piece, tree = Piece("pack", 1.2), source.tree("R5_PackBody", "R5_PackFlap")
    corner, middle = 3 if fine else 2, 0.3885

    def loop(hh: float, r: float, inset: float, depth: float | None) -> list:  # without a depth: ends deep inside the back
        # Seen from behind, the character's left is on the left, so +x runs to the left.
        out = []
        for x, z in _rounded(high.HALF_LOW - 0.0015 - inset, hh, r, corner):
            y = 0.030 if depth is None else high.pack_back(middle + z) - depth
            out.append(np.array([-x * high.pack_half(middle + z) / high.HALF_LOW, y, middle + z]))
        return out

    ids = piece.rows([loop(0.083, 0.026, 0.012, None), loop(0.083, 0.026, 0.0, 0.016), loop(0.067, 0.016, 0.016, 0.0)])
    top, n = ids[-1], len(ids[-1])
    for i in range(n // 2 - 1):
        piece.face(top[i], top[i + 1], top[n - 2 - i], top[n - 1 - i])
    piece.cut([ids[0][0], ids[1][0]])
    piece.cut(ids[1], True)
    fit(piece, tree, 0.012, 0.15, 3, hold=ids[0])
    out = [piece]
    for side in (1, -1):
        pouch = Piece("pack", 1.0)
        _box(pouch, (0.092, 0.054, 0.319), (0.126, 0.111, 0.470), "x", lambda p: _pouch_corner(p) * [side, 1, 1])
        if side < 0:
            pouch.faces = [f[::-1] for f in pouch.faces]
        out.append(pouch)
        if fine:
            out += _strap(side)
    return out


def _pouch_corner(p: np.ndarray) -> np.ndarray:
    """The pouch leans forward and narrows towards its top, as the pack does, and its round lower corner is cut short."""
    if p[2] > 0.4:
        return p - [0.004, 0.013, 0.0]
    return p + ([-0.007, 0.0, 0.004] if p[0] > 0.1 else [0.0, 0.0, 0.0])


def _strap(side: int) -> list:
    """The strap over the flap and its buckle; the strap's lower half lies flat and is only texture."""
    out, x = [], high.STRAP_X * side
    for hw, z0, z1, low, top, density in ((0.0165, 0.334, 0.4345, 0.0050, 0.0108, 0.9), (0.0245, 0.3645, 0.4110, 0.0130, 0.0160, 1.3)):
        piece = Piece("pack", density)

        def lean(p, z0=z0, low=low, top=top) -> np.ndarray:
            back = high.pack_back(p[2])
            return np.array([p[0], back + (low if p[2] == z0 else top) if p[1] > 0.0 else back - 0.004, p[2]])

        _box(piece, (x - hw, 0.0, z0), (x + hw, 1.0, z1), "y", lean)
        out.append(piece)
    return out


# --- thigh pockets -----------------------------------------------------------------------------
def raise_pockets(source: Source, legs: Piece) -> None:
    """Lets the thighs swell a little where the pockets sit. The pockets themselves are texture: plates of their own would cut
    the cloth in a jagged line at every step, and at full height the right one runs into the pistol grip."""
    co, area = np.array(legs.co), {side: source.tree(f"R5_Pocket_{tag}", f"R5_PocketFlap_{tag}") for side, tag in ((1, "L"), (-1, "R"))}
    for i, p in enumerate(co):
        side = 1 if p[0] > 0.0 else -1
        axis = np.array([0.072 * side, -0.004, p[2]])
        spot = shoot(area[side], axis + unit(p - axis) * 0.12, -unit(p - axis), 0.12) if 0.170 < p[2] < 0.300 else None
        if spot is not None:
            co[i] = p + unit(p - axis) * float(np.clip((spot - p) @ unit(p - axis), 0.0, POCKET_RISE))
    legs.co = list(co)


def clear_thigh(legs: Piece, weapon: list, room: float) -> None:
    """Presses the right thigh in wherever the pistol grip would come closer than room while the knee is up. The gloves
    hold the gun in every clip, so its place against the thigh in a few keys is all there is to know."""
    spots, gun_co, gun_tri = [], [], []
    share = np.vstack([np.eye(3), 0.5 - 0.5 * np.eye(3), np.random.default_rng(2).dirichlet([1, 1, 1], 24)])  # corners cut deepest
    for piece in weapon:
        spots.append(np.einsum("sk,tkj->tsj", share, np.array(piece.co)[piece.triangles()]).reshape(-1, 3))
        gun_tri.append(piece.triangles() + sum(map(len, gun_co)))
        gun_co.append(np.array(piece.co))
    gun_at, gun_co, gun_tri = (np.concatenate(v) for v in (spots, gun_co, gun_tri))
    co, tri = np.array(legs.co), legs.triangles()
    tri = tri[(co[tri][:, :, 2] < 0.330).all(1) & (co[tri][:, :, 0] < 0.0).all(1)]
    keys = [clips.deltas(name)[k] for name in ("RunAim", "RunAimKick") for k in (3, 4, 5, 6)]
    for _ in range(60):
        legs.co = list(co)
        bones, share = bound(legs)  # a vertex that moves takes the weights of its new place
        into = unit(co * [0.0, 0.0, 1.0] + [-0.072, -0.004, 0.0] - co)  # only towards the leg's middle, or the cloth would slide off
        push, clear = np.zeros(len(co)), True
        for posed in keys:
            m, now = posed["weapon"], weights.skin(co, bones, share, posed)
            tree = BVHTree.FromPolygons(now.tolist(), tri.tolist(), all_triangles=True)
            there, leg = gun_at @ m[:3, :3].T + m[:3, 3], now[tri].reshape(-1, 3)
            close = []
            for spot in there[((there > leg.min(0) - 0.004) & (there < leg.max(0) + 0.004)).all(1)]:
                near, normal, face, _ = tree.find_nearest(Vector(spot), 0.02)
                if near is not None and (gap := (Vector(spot) - near).dot(normal)) < room:
                    close.append((face, room - gap))
            # An edge of the cloth can still cut the grip between two of its spots.
            hard = BVHTree.FromPolygons((gun_co @ m[:3, :3].T + m[:3, 3]).tolist(), gun_tri.tolist(), all_triangles=True)
            close += [(face, room) for face in {pair[0] for pair in tree.overlap(hard)}]
            for face, far in close:
                clear = clear and far < 3e-4
                a, b, c = now[tri[face]]
                normal = unit(np.cross(b - a, c - a))
                for v in tri[face]:
                    turn = sum(posed[sk.BONES[bones[v, k]]][:3, :3] * share[v, k] for k in range(2))
                    push[v] = max(push[v], far * 0.5 / max(-normal @ turn @ into[v], 0.4))
        if clear:
            break
        co += into * np.minimum(push, 0.0015)[:, None]  # small steps, so none goes further than it must


# --- gun ---------------------------------------------------------------------------------------
def _yz(a: float, b: float) -> tuple:
    return px((a, b))[0]


def _hull(piece: Piece, fine: bool) -> None:
    """The body as an eight- or six-sided bar whose belly steps down towards the fore grip."""
    stations = ((50, 0.0225, 122, 268), (97, 0.0285, 107, 288), (400, 0.0285, 107, 296), (452, 0.0285, 107, 330), (690, 0.0285, 107, 330)) \
        if fine else ((52, 0.0265, 109, 284), (400, 0.0280, 107, 296), (690, 0.0280, 107, 328))
    rows = []
    for a, half, top, bottom in stations:
        y, z1 = _yz(a, top)
        z0 = _yz(a, bottom)[1]
        if fine:
            c = 0.0125
            sec = [(half, z0 + 0.018), (half, z1 - c), (half - c, z1), (c - half, z1),
                   (-half, z1 - c), (-half, z0 + 0.018), (0.008 - half, z0), (half - 0.008, z0)]
        else:
            sec = [(half, z1 - 0.013), (half * 0.6, z1), (-half * 0.6, z1), (-half, z1 - 0.013), (-half * 0.92, z0), (half * 0.92, z0)]
        rows.append([np.array([x, y, z]) for x, z in sec])
    ids = piece.rows(rows)
    piece.cut([r[-1] for r in ids])
    piece.cap(ids[0][::-1])
    piece.cap(ids[-1])


def _side_box(piece: Piece, corners: list, half: float, skip=()) -> None:
    """A plate cut out in the side view: corners in reference pixels that turn left seen from the gun's left (+x)."""
    pts = [_yz(*c) for c in corners]
    left, right = (piece.add([np.array([s * half, y, z]) for y, z in pts]) for s in (1, -1))
    piece.face(*left[::-1])
    piece.face(*right)
    n = len(pts)
    for i in range(n):
        if i not in skip:
            piece.face(left[i], left[(i + 1) % n], right[(i + 1) % n], right[i])


def _muzzle(fine: bool) -> Piece:
    n = 10 if fine else 8
    grow = math.sqrt((math.tau / n) / math.sin(math.tau / n))
    zero = _yz(0, 213)[1]
    profile = ((0.0270, 688), (0.0362, 702), (0.0350, 800), (0.0215, 803), (0.0195, 730)) if fine else \
        ((0.0270, 688), (0.0365, 702), (0.0345, 803), (0.0195, 775))
    piece, a = Piece("gun", 1.0), math.tau * (np.arange(n) + 0.5) / n
    # Seen from the front, looking along the barrel, the rings turn left.
    ids = piece.rows([[np.array([math.cos(t) * r * grow, _yz(at, 0)[0], zero + math.sin(t) * r * grow]) for t in a] for r, at in profile])
    piece.cap(ids[-1], fine)
    piece.cut([r[0] for r in ids])
    if fine:
        piece.cut(ids[2], True)
    return piece


def gun(source: Source, fine: bool) -> list:
    hull = Piece("gun", 0.9)
    _hull(hull, fine)
    out = [hull]

    def plate(corners, half: float, skip=()) -> None:
        piece = Piece("gun", 0.8)
        _side_box(piece, corners, half, skip)
        out.append(piece)

    grip = [(128, 280), (290, 280), (238, 455), (250, 526), (78, 526), (70, 470)] if fine else \
        [(130, 280), (285, 280), (245, 526), (74, 526)]
    plate(grip[::-1], 0.0205, (len(grip) - 2,))
    if fine:
        plate([(280, 285), (500, 285), (444, 392), (412, 412), (270, 412)][::-1], 0.0115, (3,))
        plate([(207, 125), (214, 82), (424, 83), (440, 125)][::-1], 0.0190, (3,))
        plate([(240, 90), (246, 38), (332, 38), (338, 90)][::-1], 0.0145, (3,))
        plate([(123, 125), (127, 68), (193, 68), (197, 125)][::-1], 0.0150, (3,))
        plate([(568, 120), (582, 81), (656, 81), (668, 120)][::-1], 0.0120, (3,))
    else:
        plate([(207, 125), (214, 82), (424, 83), (440, 125)][::-1], 0.0190, (3,))
        plate([(236, 90), (246, 38), (332, 38), (342, 90)][::-1], 0.0145, (3,))
    out.append(_muzzle(fine))
    m = sk.rest().gun
    for piece in out:
        piece.co = [m[:3, :3] @ p + m[:3, 3] for p in piece.co]
    return out
