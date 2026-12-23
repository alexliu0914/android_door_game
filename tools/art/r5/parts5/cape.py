"""R5 orange shoulder cape and the round collar clasp.

The cape is a hand-designed sheet, not a simulation. It is a polar grid: columns run round the
neck, rows run from the neck edge to the hem. Every column is one Bezier profile whose end points
and slopes come from KEYS, a table by direction that is splined smoothly round the body. The sheet
is open at the front, so each lobe ends in its own soft corner beside the clasp.
"""
from __future__ import annotations

import math

import bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from bust import geo
from bust import mats as M

from . import suit_cage, suit_folds, suit_skin
from .suit_cage import table
from .suit_trim import COLLAR

# Direction from the front in degrees (the same on both sides), then:
# neck radius, neck height, hem radius, hem height, slope below horizontal at the neck and at the hem.
KEYS = np.array([
    (8.0, 0.0900, 0.4968, 0.0938, 0.4905, 74.0, 86.0),
    (18.0, 0.0878, 0.5080, 0.1015, 0.4785, 64.0, 86.0),
    (30.0, 0.0858, 0.5180, 0.1135, 0.4655, 54.0, 87.0),
    (42.0, 0.0828, 0.5270, 0.1310, 0.4574, 45.0, 88.0),
    (54.0, 0.0803, 0.5347, 0.1525, 0.4608, 38.0, 91.0),
    (66.0, 0.0785, 0.5395, 0.1670, 0.4660, 33.0, 96.0),
    (78.0, 0.0777, 0.5421, 0.1650, 0.4735, 31.0, 99.0),
    (90.0, 0.0775, 0.5430, 0.1610, 0.4805, 29.0, 100.0),
    (102.0, 0.0780, 0.5432, 0.1645, 0.4755, 29.0, 101.0),
    (115.0, 0.0788, 0.5428, 0.1705, 0.4697, 29.0, 101.0),
    (130.0, 0.0800, 0.5415, 0.1655, 0.4692, 32.0, 95.0),
    (147.0, 0.0812, 0.5385, 0.1525, 0.4655, 41.0, 82.0),
    (164.0, 0.0822, 0.5340, 0.1395, 0.4510, 46.0, 73.0),
    (173.0, 0.0826, 0.5315, 0.1355, 0.4425, 47.0, 70.0),
    (180.0, 0.0827, 0.5305, 0.1345, 0.4380, 47.0, 69.0),
])
FRONT = 8.0  # degrees from the centre line where a lobe ends
COLUMNS = 113
HALF = 0.0030  # half the cloth thickness
# Rows near the hem: distance from the edge, then the height of the outer and the depth of the inner
# face there. This is the hem folded under: a fat bead whose lowest point is turned inwards, a
# groove where the stitches sit, then plain cloth.
HEM_ROWS = [(0.0, 0.0038, 0.0060), (0.0030, 0.0059, 0.0064), (0.0064, 0.0068, 0.0062), (0.0096, 0.0061, 0.0055),
            (0.0119, 0.0041, 0.0046), (0.0135, 0.0023, 0.0038), (0.0158, 0.0032, 0.0032), (0.0200, 0.0036, 0.0030)]
STITCH_ROW = 5
# The neck edge is turned over as well: a flatter, softer roll.
NECK_ROWS = [(0.0, 0.0040, 0.0034), (0.0040, 0.0058, 0.0034), (0.0090, 0.0056, 0.0030), (0.0135, 0.0034, 0.0030),
             (0.0175, 0.0030, 0.0030)]
PLAIN_ROWS = 7
TIP = 0.0044  # half thickness of the front corners, where bead and groove have no room
HEM_IN = 0.0068  # depth of the bead under the middle of the cloth, with its rounding
SLEEVE_R = 0.0345  # measured on parts5/suit.py with out/cape/gap.py
SLEEVE_DROP = 0.010  # the sleeve hangs this far below the bone, on the side turned from the sky
CLEAR = 0.0022
# The lobe over an arm that holds the gun up. By direction from the front: how far the hem is drawn in
# from its rest radius, and how far it sinks from its rest height where no sleeve is in the way. Behind
# the raised arm the shoulder no longer fills the cloth, so its end drops into one round fall.
DRAPE = np.array([
    (8.0, 0.0, 0.0),
    (18.0, 0.0, 0.0),
    (30.0, -0.0010, 0.0),
    (42.0, -0.0050, 0.0),
    (54.0, -0.0110, 0.0),
    (66.0, -0.0140, 0.0),
    (78.0, -0.0140, -0.0045),
    (90.0, -0.0130, -0.0100),
    (102.0, -0.0160, -0.0050),
    (115.0, -0.0185, 0.0),
    (130.0, -0.0090, 0.0),
    (147.0, 0.0, 0.0),
    (180.0, 0.0, 0.0),
])
STIFF = 0.02
DRAPE_PULL = 0.001  # how strongly the hem is drawn to its rest line against its stiffness
REST_ON = 0.0012  # the draped hem lies on the sleeve, all but touching


def _spline(xs: np.ndarray, ys: np.ndarray, at: np.ndarray, flat_start: bool = False) -> np.ndarray:
    """A C2 cubic through the keys, level at the back centre so both halves meet smoothly."""
    n = len(xs)
    h = np.diff(xs)
    slope = np.diff(ys) / h
    a, b = np.zeros((n, n)), np.zeros(n)
    for i in range(1, n - 1):
        a[i, i - 1 : i + 2] = h[i - 1], 2 * (h[i - 1] + h[i]), h[i]
        b[i] = 6 * (slope[i] - slope[i - 1])
    if flat_start:
        a[0, 0], a[0, 1], b[0] = 2 * h[0], h[0], 6 * slope[0]
    else:
        a[0, 0] = 1.0
    a[-1, -1], a[-1, -2], b[-1] = 2 * h[-1], h[-1], -6 * slope[-1]
    m = np.linalg.solve(a, b)
    k = np.clip(np.searchsorted(xs, at) - 1, 0, n - 2)
    u, v = at - xs[k], xs[k + 1] - at
    return ((m[k] * v**3 + m[k + 1] * u**3) / (6 * h[k]) + (ys[k] / h[k] - m[k] * h[k] / 6) * v
            + (ys[k + 1] / h[k] - m[k + 1] * h[k] / 6) * u)


def _angles() -> np.ndarray:
    """Column directions from one front corner round the back to the other, closer at the corners."""
    fine = np.linspace(FRONT, 360.0 - FRONT, 4001)
    side = np.minimum(fine, 360.0 - fine)
    density = 1.0 + 1.6 * np.exp(-(((side - FRONT) / 16.0) ** 2)) + 0.7 * np.exp(-(((180.0 - side) / 16.0) ** 2))
    total = np.concatenate([[0.0], np.cumsum((density[1:] + density[:-1]) * 0.5)])
    out = np.interp(np.linspace(0.0, total[-1], COLUMNS), total, fine)
    return (out - out[::-1] + 360.0) * 0.5


def _bump(x: np.ndarray, width: float) -> np.ndarray:
    return np.exp(-((x / width) ** 2))


def _smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def _folds(side: np.ndarray, t: np.ndarray) -> np.ndarray:
    """Soft directional folds: they start at the neck and die out before the hem. A pinch at the
    front of each shoulder, one from the back of each shoulder running to the point of the V, and
    a dip just outside the neck, so the neck edge reads as a turned-over roll."""
    fade = (0.10 + 0.90 * _smooth(t * 4.0)) * (1.0 - _smooth((t - 0.32) / 0.63))
    front = 0.0045 * _bump(side - (70.0 + 10.0 * t), 9.0) - 0.0034 * _bump(side - (52.0 + 6.0 * t), 10.0)
    back = 0.0040 * _bump(side - (113.0 + 16.0 * t), 8.0) - 0.0056 * _bump(side - (130.0 + 46.0 * t), 8.0)
    roll = -0.0020 * _bump(t - 0.25, 0.13) * _smooth((side - 30.0) / 30.0) * (1.0 - 0.6 * _smooth((side - 135.0) / 30.0))
    return (front + back) * fade + roll


def _profile(angles: np.ndarray, t: np.ndarray, lift: np.ndarray | None = None, fall: np.ndarray | float = 0.0,
             drape: np.ndarray | None = None) -> np.ndarray:
    """The middle of the cloth at each direction (degrees, 0 front, 90 the character's left) and
    parameter t (rows x columns, 0 neck, 1 hem). fall draws the hem in towards the body. In the
    directions marked by drape, lift and fall come from _drape and count as they are."""
    side = np.minimum(angles, 360.0 - angles)
    rn, zn, rh, zh, s0, s1 = (_spline(KEYS[:, 0], KEYS[:, k], side) for k in range(1, 7))
    rh = rh - fall
    rest = zn - zh
    if lift is not None:
        # A raised arm carries the hem up. The whole curve is redrawn between
        # the neck and the higher hem, so it stays one smooth fall however far it is lifted.
        room = 0.90 * rest * _smooth((rest - 0.004) / 0.040) + 1e-6
        exact = lift
        lift = np.maximum(lift, 1e-7)
        wanted = lift
        lift = (lift**-6.0 + room**-6.0) ** (-1.0 / 6.0)  # a soft limit: the hem always stays below the neck
        # What the limit takes away goes, in part, into the neck edge of the lobe riding on the arm.
        ride = 0.010 * np.tanh(0.45 * (wanted - lift) / 0.010)
        carry = (0.25 - 0.55 * _smooth((100.0 - side) / 35.0)) * _smooth((side - 18.0) / 30.0) * lift
        if drape is not None:
            lift, ride, carry = np.where(drape, exact, lift), np.where(drape, 0.0, ride), np.where(drape, 0.0, carry)
        zn, zh = zn + ride, zh + ride
        zh = zh + lift
        # A front lobe lying on a raised arm draws in, or its end would stand off the shoulder as a flick.
        rh = rh + carry
    drop = zn - zh
    s0, s1 = np.radians(s0) * (0.35 + 0.65 * drop / rest), np.radians(s1)
    chord = np.hypot(rh - rn, drop)
    pull = (0.27 - 0.08 * _bump(side - 92.0, 48.0)) * chord  # a straighter fall over the shoulders
    full = 0.0
    if drape is not None:
        # A draped shoulder end is round: it turns down early and hangs, so its hem cannot stand out as a tip.
        full = drape * _bump(side - 104.0, 34.0)
        pull, s1 = pull + 0.36 * full * chord, s1 - math.radians(7.0) * full
    # A lifted lobe is held up by the arm in its middle and hangs from there: it leaves the neck
    # flatter and turns down over a fuller curve, instead of stiffening into a flat plate.
    held = np.clip((rest - drop) / rest, 0.0, 1.0)
    r1, z1 = rn + (0.38 + 0.12 * full) * chord * np.cos(s0), zn - np.minimum(0.38 * chord * np.sin(s0), (0.45 - 0.32 * held) * drop)
    r2, z2 = rh - pull * np.cos(s1), zh + np.minimum(pull * np.sin(s1), np.minimum(0.45 + 0.50 * held + 0.32 * full, 0.95) * drop)
    b0, b1, b2, b3 = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t**3
    r = rn * b0 + r1 * b1 + r2 * b2 + rh * b3
    z = zn * b0 + z1 * b1 + z2 * b2 + zh * b3
    # A lifted lobe lies flatter, so its folds open up too, but never quite: flat cloth looks stiff.
    z = z + _folds(side, t) * np.clip(1.0 - 1.4 * (rest - drop) / rest, 0.35 * np.clip((drop - 0.012) / 0.030, 0.0, 1.0), 1.0)
    a = np.radians(angles)
    return np.stack([r * np.sin(a), -r * np.cos(a), np.broadcast_to(z, r.shape)], axis=-1)


def _to_bone(p: np.ndarray, a: np.ndarray, b: np.ndarray, ra: float, rb: float) -> np.ndarray:
    """Distance to a sleeve: a capsule from a to b whose radius runs from ra to rb."""
    ab = b - a
    k = np.clip(((p - a) @ ab) / (ab @ ab), 0.0, 1.0)
    return np.linalg.norm(p - (a + k[..., None] * ab), axis=-1) - (ra + (rb - ra) * k)


def _arm_lift(rig, angles: np.ndarray) -> np.ndarray:
    """How far each direction's hem must rise to pass over the sleeves. The need is widened, then
    averaged over the same width, so the result covers it everywhere and never jumps."""
    grid = np.arange(0.0, 360.0, 3.0)
    t = np.linspace(0.15, 1.0, 18)[:, None] * np.ones(len(grid))
    into = rig.torso.inverted()
    bones = []
    for side in (1, -1):
        shoulder, elbow, wrist = (np.array(into @ v) for v in rig.arms[side][:3])
        for a, b in ((shoulder, elbow), (elbow, wrist)):
            along = (b - a) / np.linalg.norm(b - a)
            up = np.array([0.0, 0.0, 1.0]) - along * along[2]
            # An arm swung forward turns its deeper front side to the sky.
            swung = min(max(-1.5 * along[1], 0.0), 1.0)
            shift = up / max(np.linalg.norm(up), 1e-6) * SLEEVE_DROP * (1.0 - 0.3 * swung)
            # The cloth bunches on the outside of a bent elbow.
            full, elbow_full = 0.0075 * swung, 0.0170 * swung
            ends = (full, elbow_full) if b is elbow else (elbow_full, full)
            bones.append((a - shift, b - shift, SLEEVE_R + ends[0], SLEEVE_R + ends[1]))
    need = np.full(len(grid), 0.0)
    keep = HALF + CLEAR + (HEM_IN - HALF - 0.0008) * _smooth((t - 0.60) / 0.22)
    done = (np.minimum(grid, 360.0 - grid) < FRONT)
    for step in range(0, 46):
        p = _profile(np.where(done, 90.0, grid), t, np.full(len(grid), step * 0.0015))
        gap = (np.min([_to_bone(p, *bone) for bone in bones], axis=0) - keep).min(axis=0)
        fresh = ~done & (gap >= 0.0)
        need[fresh] = step * 0.0015
        done = done | fresh
        if done.all():
            break
    need[~done] = need.max()
    reach = 3  # columns of 3 degrees: wider, and the shoulder beside a raised arm would lift as well
    wide = np.max([np.roll(need, k) for k in range(-reach, reach + 1)], axis=0)
    weights = np.cos(np.linspace(-1, 1, 2 * reach + 3)[1:-1] * math.pi / 2) ** 2
    even = sum(w * np.roll(wide, k) for w, k in zip(weights / weights.sum(), range(-reach, reach + 1)))
    return np.interp(angles, np.append(grid, 360.0), np.append(even, even[0]))


def _sleeves(rig) -> BVHTree:
    """The uniform's cage in this pose, in the torso frame."""
    cage = suit_cage.build()
    skin = suit_skin.Skin(cage)
    bends = skin.bends(rig)
    push = suit_folds.displacement(cage, suit_cage.normals(cage.co, cage.faces), skin.flex(bends))
    co = skin.pose(cage.co + suit_cage.normals(cage.co, cage.faces) * push[:, None], bends)
    return BVHTree.FromPolygons([Vector(p) for p in co], cage.faces.tolist())


def _drape(rig, angles: np.ndarray):
    """The left lobe over the arm that holds the gun up: lift and fall by direction (0 to 180). The hem
    is the line of least bending that stays above the real sleeve and otherwise near its rest height."""
    grid = np.arange(FRONT, 181.0, 2.0)
    fall = -_spline(DRAPE[:, 0], DRAPE[:, 1], grid)
    wish = _spline(DRAPE[:, 0], DRAPE[:, 2], grid)
    cloth = _sleeves(rig)
    t = np.linspace(0.30, 1.0, 15)[:, None] * np.ones(len(grid))
    keep = HALF + REST_ON + (HEM_IN - HALF) * _smooth((t - 0.60) / 0.22)
    marked = np.ones(len(grid), bool)
    floor, open_ = wish.copy(), (grid > 12.0) & (grid < 112.0)
    for _ in range(80):
        if not open_.any():
            break
        p = _profile(grid, t, floor, fall, marked)
        for i in np.where(open_)[0]:
            for q, k in zip(p[:, i], keep[:, i]):
                near, normal, _, _ = cloth.find_nearest(Vector(q))
                if (Vector(q) - near).dot(normal) < k:
                    floor[i] += 0.001
                    break
            else:
                open_[i] = False
    # The hem's height, not its lift, has to be smooth: both hang on the same rest line.
    rest = _spline(KEYS[:, 0], KEYS[:, 4], grid)
    n = len(grid)
    bend = np.diff(np.eye(n), 2, axis=0)
    pull = DRAPE_PULL * (0.3 + 0.7 * _smooth((grid - 25.0) / 40.0)) + 1e3 * (grid < FRONT + 1.0) + 10.0 * _smooth((grid - 104.0) / 16.0)
    # Alternates between a stiff line and the heights the sleeve allows until both agree.
    low = np.where(floor > wish, rest + floor, -1.0)
    solve = np.linalg.inv(bend.T @ bend + np.diag(pull) + STIFF * np.eye(n))
    line, off = rest + floor, np.zeros(n)
    for _ in range(1500):
        soft = solve @ (pull * (rest + wish) + STIFF * (line - off))
        line = np.maximum(soft + off, low)
        off += soft - line
    side = np.minimum(angles, 360.0 - angles)
    return np.interp(side, grid, line - rest), np.interp(side, grid, fall)


def _fall(angles: np.ndarray, lift: np.ndarray) -> np.ndarray:
    """Behind an arm that reaches forward nothing holds the shoulder end out: it falls in."""
    side = np.minimum(angles, 360.0 - angles)
    front = (side > 30.0) & (side < 66.0)
    out = np.zeros(len(angles))
    for half in (angles < 180.0, angles >= 180.0):
        out[half] = 0.32 * lift[front & half].mean()
    return out * _bump(side - 106.0, 23.0)


def _rows(angles: np.ndarray, lift: np.ndarray, drape: tuple | None = None):
    """Lays the rows out by distance from the hem and the neck. Returns points and the
    outer and inner thickness."""
    fine = np.linspace(0.0, 1.0, 161)
    fall = _fall(angles, lift)
    left = np.zeros(len(angles), bool)
    if drape is not None:
        left = angles <= 180.0
        lift, fall = np.where(left, drape[0], lift), np.where(left, drape[1], fall)
    dense = _profile(angles, fine[:, None] * np.ones(len(angles)), lift, fall, left)
    step = np.linalg.norm(np.diff(dense, axis=0), axis=-1)
    length = np.vstack([np.zeros(len(angles)), np.cumsum(step, axis=0)])
    total = length[-1]
    # The hem crosses the columns at a slant on the lobes: stretch, so the bead keeps its width.
    hem = np.gradient(dense[-1], axis=0)
    down = dense[-1] - dense[-12]
    cosine = np.sum(hem * down, axis=1) / (np.linalg.norm(hem, axis=1) * np.linalg.norm(down, axis=1))
    slant = 1.0 / np.sqrt(np.clip(1.0 - cosine**2, 0.3, 1.0))
    fit = np.minimum(slant, 0.62 * total / HEM_ROWS[-1][0])
    near_hem = [total - d * fit for d, _, _ in HEM_ROWS]
    fit_neck = np.minimum(1.0, 0.25 * total / NECK_ROWS[-1][0])
    near_neck = [d * fit_neck for d, _, _ in NECK_ROWS]
    lo, hi = near_neck[-1], near_hem[-1]
    places = near_neck + [lo + (hi - lo) * k / (PLAIN_ROWS + 1) for k in range(1, PLAIN_ROWS + 1)] + near_hem[::-1]
    points = np.zeros((len(places), len(angles), 3))
    for i in range(len(angles)):
        at = np.interp([p[i] for p in places], length[:, i], fine)
        points[:, i] = _profile(angles[i : i + 1], at[:, None], lift[i : i + 1], fall[i : i + 1], left[i : i + 1])[:, 0]
    # At the narrow front corner the groove would pinch the edge: it fades out there.
    side = np.minimum(angles, 360.0 - angles)
    full = _smooth((side - FRONT - 1.0) / 12.0)
    thick = []
    for k in (1, 2):
        face = [r[k] for r in NECK_ROWS] + [HALF + 0.0001] * PLAIN_ROWS + [r[k] for r in HEM_ROWS][::-1]
        thick.append(np.array(face)[:, None] * full + TIP * (1.0 - full))
    return points, np.stack(thick)


def _shape(rig, angles: np.ndarray):
    """The finished grid for a pose. Where an extreme arm would crease the hem, the lift is spread
    a little wider until the hem is one smooth line again."""
    need = _arm_lift(rig, angles)
    drape = _drape(rig, angles) if 1 in rig.grips else None
    away = np.minimum(angles, 360.0 - angles) - FRONT
    for attempt in range(31):
        # The clasp holds the lobes' front corners down: the lift grows from there.
        lift = need * _smooth(away / (25.0 + 3.0 * attempt)) * (1.0 if attempt < 30 else 0.0)
        points, half = _rows(angles, lift, drape)
        try:
            _check(points, angles, float(lift.max()))
            return points, half
        except AssertionError:
            if attempt == 30:
                raise
            for _ in range(2):
                need[1:-1] = (need[:-2] + 2.0 * need[1:-1] + need[2:]) * 0.25


def _check(points: np.ndarray, angles: np.ndarray, lift: float = 0.0) -> None:
    """The two promises: every direction only ever falls from neck to hem, and the hem is one
    smooth line with no flick."""
    fall = -np.diff(points[:, :, 2], axis=0)
    assert fall.min() > 0.0, f"cape rises towards the hem at {angles[int(fall.min(axis=0).argmin())]:.0f} degrees"
    at = np.arange(FRONT, 360.0 - FRONT + 0.1, 4.0)
    hem = np.interp(at, angles, points[-1, :, 2])
    bend = np.abs(np.diff(hem, 2))
    bend[np.abs(at[1:-1] - 180.0) < 13.0] = 0.0  # the point of the V is meant to turn
    side = np.minimum(at[1:-1], 360.0 - at[1:-1])
    bend[side < FRONT + 8.0] *= 0.55  # so is the rounded front corner
    # A lobe pushed up by an arm that points forward has to climb quickly from the clasp.
    bend[side < 52.0] *= 1.0 - 0.35 * min(lift / 0.03, 1.0)
    limit = 0.0020 + 0.0014 * min(lift / 0.03, 1.0)  # a hem draped over a raised arm may turn a little more
    assert bend.max() < limit, f"hem height has a kink of {bend.max():.4f} m at {at[1 + int(bend.argmax())]:.0f} degrees"
    turns, way, last = 0, 0, hem[0]
    for z in hem:  # count changes of direction, ignoring anything under a millimetre and a half
        if way == 0:
            way, last = (int(np.sign(z - last)), z) if abs(z - last) > 0.0015 else (0, last)
        elif (z - last) * way > 0:
            last = z
        elif abs(z - last) > 0.0015:
            turns, way, last = turns + 1, -way, z
    allowed = 5 if lift < 0.015 else 7
    assert turns <= allowed, f"hem height wobbles: {turns} turning points"


def _normals(points: np.ndarray) -> np.ndarray:
    down = np.gradient(points, axis=0)
    along = np.gradient(points, axis=1)
    n = np.cross(down, along)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n if n[3, len(n[0]) // 2, 2] > 0 else -n


def _limit(grid: np.ndarray) -> np.ndarray:
    """Where the subdivided surface ends up for each cage vertex (cubic B-spline mask)."""
    out = grid.copy()
    out[1:-1] = (grid[:-2] + 4 * grid[1:-1] + grid[2:]) / 6
    side = out.copy()
    side[:, 1:-1] = (out[:, :-2] + 4 * out[:, 1:-1] + out[:, 2:]) / 6
    return side


def _hollow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """0 on open cloth, up to 1 along the bottom of a fold."""
    out = np.zeros(points.shape[:2])
    gap = 4
    mean = (points[:, : -2 * gap] + points[:, 2 * gap :]) * 0.5
    out[:, gap:-gap] = np.sum((mean - points[:, gap:-gap]) * normals[:, gap:-gap], axis=-1)
    return np.clip(out / 0.0022, 0.0, 1.0)


def _paint(bm, top: list, low: list, half: np.ndarray, hollow: np.ndarray) -> None:
    """A painted shade per vertex, as on a finished figure: deeper orange in the folds, in the
    stitched groove, on the lower lip of the hem and on the underside; full colour elsewhere."""
    layer = bm.verts.layers.float_color["shade"]
    lip = {len(top) - 1: 0.85, len(top) - 2: 0.52, len(top) - 3: 0.18}
    for j, (row, under) in enumerate(zip(top, low)):
        for i, (v, w) in enumerate(zip(row, under)):
            groove = min(max((0.0030 - half[j, i]) / 0.0008 * (j > len(top) // 2), 0.0), 1.0)
            dark = min(groove + lip.get(j, 0.0) + 0.30 * hollow[j, i], 1.0)
            v[layer] = (1.0 - 0.10 * dark, 1.0 - 0.36 * dark, 1.0 - 0.36 * dark, 1.0)
            w[layer] = (0.62, 0.40, 0.34, 1.0)


def _cloth(mats):
    """Saturated orange cloth with the painted shade multiplied in and little white reflection."""
    known = "cape5" in mats
    cloth = M.variant(mats, "cape5", "#FF8000", rough=0.55, kind="felt")
    if known or not cloth.name.startswith("R5_"):
        return cloth
    tree = cloth.node_tree
    node = tree.nodes["Principled BSDF"]
    node.inputs["Specular IOR Level"].default_value = 0.13
    # A trace of its own colour stands in for light glowing through the cloth, so shade stays orange.
    node.inputs["Emission Color"].default_value = (1.0, 0.20, 0.0, 1.0)
    node.inputs["Emission Strength"].default_value = 0.08
    source = node.inputs["Base Color"].links[0].from_socket
    # The shared felt varies its brightness in patches the size of a shoulder, which reads as stains
    # on such a bright colour: keep only a trace of it. The fine grain is in the bump.
    spread = source.node.inputs["Value"].links[0].from_node
    spread.inputs["To Min"].default_value, spread.inputs["To Max"].default_value = 0.988, 1.012
    shade = tree.nodes.new("ShaderNodeAttribute")
    shade.attribute_name = "shade"
    mix = tree.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs["Fac"].default_value = 1.0
    tree.links.new(source, mix.inputs["Color1"])
    tree.links.new(shade.outputs["Color"], mix.inputs["Color2"])
    tree.links.new(mix.outputs["Color"], node.inputs["Base Color"])
    return cloth


def build_cape(mats, rig) -> list:
    angles = _angles()
    points, thick = _shape(rig, angles)
    normals = _normals(points)
    outer = points + normals * thick[0][..., None]
    inner = points - normals * thick[1][..., None]

    bm = bmesh.new()
    bm.verts.layers.float_color.new("shade")
    top = geo.add_rows(bm, [[Vector(p) for p in row] for row in outer])
    low = geo.add_rows(bm, [[Vector(p) for p in row] for row in inner])
    geo.grid_faces(bm, top, closed_u=False)
    geo.grid_faces(bm, low, closed_u=False)
    _paint(bm, top, low, thick[0], _hollow(points, normals))
    # The rim: a half round swept along the whole border, neck, front corner, hem and back again.
    rows_n, cols_n = points.shape[:2]
    border = [(0, i) for i in range(cols_n)] + [(j, cols_n - 1) for j in range(1, rows_n)]
    border += [(rows_n - 1, i) for i in range(cols_n - 2, -1, -1)] + [(j, 0) for j in range(rows_n - 2, 0, -1)]
    loop = np.array([points[k] for k in border])
    faces_out = np.array([normals[k] for k in border])
    upper, lower = np.array([outer[k] for k in border]), np.array([inner[k] for k in border])
    tangent = np.roll(loop, -1, axis=0) - np.roll(loop, 1, axis=0)
    away = np.cross(faces_out, tangent)
    away /= np.linalg.norm(away, axis=1, keepdims=True)
    middle = loop.mean(axis=0)
    if np.sum(away[cols_n + rows_n + 40] * (loop[cols_n + rows_n + 40] - middle)) < 0:
        away = -away
    centre = (upper + lower) * 0.5
    arm = (upper - lower) * 0.5
    size = np.linalg.norm(arm, axis=1, keepdims=True)
    rings = [[top[j][i] for j, i in border]]
    for degrees in (50.0, 0.0, -50.0):
        c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
        ring = centre + arm * s * 1.08 + away * size * c * 1.12
        rings.append([bm.verts.new(Vector(p)) for p in ring])
        for v in rings[-1]:
            v[bm.verts.layers.float_color["shade"]] = (0.84, 0.60, 0.58, 1.0) if s > 0.1 else (0.70, 0.46, 0.40, 1.0)
    rings.append([low[j][i] for j, i in border])
    geo.grid_faces(bm, rings, closed_u=True)
    cape = geo.make_object("R5_Cape", bm, _cloth(mats), rig.torso, subsurf=2)

    row = rows_n - 1 - STITCH_ROW
    surface = _limit(outer)
    keep = slice(2, -2)
    bm = bmesh.new()
    geo.dashes(bm, [Vector(p) for p in surface[row][keep]], [Vector(n) for n in normals[row][keep]],
               dash=0.0066, gap=0.0036, width=0.0011, lift=-0.0003, count=86)
    thread = M.variant(mats, "cape5_thread", "#D65C08", rough=0.75, kind="grain")
    return [cape, geo.make_object("R5_CapeStitch", bm, thread, rig.torso, subsurf=1)]


CLASP_Z, CLASP_R = 0.5130, 0.0212
TAB_T = 0.0027  # how far the tab stands proud of the collar
TAB_END = 84.0  # degrees from the front: there the tab has sunk into the collar, under the cape's neck edge


def _collar(degrees: float):
    """Height of the collar's top there, and a function from height to the radius of its outer face."""
    top, bottom, r_top, r_bottom = table(COLLAR, abs(degrees))

    def radius(z: float) -> float:
        v = min(max((z - bottom) / (top - bottom), 0.0), 1.0)
        return r_bottom + (r_top - r_bottom) * v**0.85 + 0.0010 * math.sin(math.pi * v) + 0.0026

    return top, radius


def _tab_outline() -> list:
    """The tab unrolled: pairs of (degrees round the collar, height) for its edge and for the spine
    point each edge point faces. A half circle under the chin, then a band as high as the collar."""
    wide = math.degrees(CLASP_R / 0.0800)
    out = []
    for k in range(25):  # from the top of the half circle round the free end to its bottom
        a = math.radians(90.0 + 180.0 * k / 24)
        out.append(((math.cos(a) * wide, CLASP_Z + math.sin(a) * CLASP_R), (0.0, CLASP_Z)))
    stations = [TAB_END * (k / 22) ** 1.15 for k in range(1, 23)]

    def edges(d):
        join = float(_smooth(d / 17.0))
        up = (CLASP_Z + CLASP_R) * (1.0 - join) + (_collar(d)[0] + 0.0003) * join
        return up, CLASP_Z - CLASP_R + 0.0170 * float(_smooth(d / 48.0))

    for d in stations:
        up, low = edges(d)
        out.append(((d, low), (d, (up + low) * 0.5)))
    for d in reversed(stations):
        up, low = edges(d)
        out.append(((d, up), (d, (up + low) * 0.5)))
    return out


def _tab_point(degrees: float, z: float, h: float) -> Vector:
    """h metres off the collar's outer face."""
    r = _collar(degrees)[1](z) + h
    a = math.radians(degrees)
    return Vector((math.sin(a) * r * 0.985, 0.002 - math.cos(a) * r, z))


def _tab_height(degrees: float) -> float:
    return TAB_T - 0.0050 * float(_smooth((degrees - 46.0) / (TAB_END - 48.0)))


def build_clasp(mats, rig) -> list:
    """The collar's own end, laid over the other one: a rounded tab with one crisp edge all round and a
    domed gold button. It is as high as the collar, so on the character's left it simply becomes the
    collar, and where it runs out it is hidden by the neck edge of the cape."""
    outline = _tab_outline()
    # (distance in from the edge, height relative to the tab's face)
    profile = [(0.0030, -0.0068), (0.0002, -0.0060), (0.0, -0.0030), (0.0, -0.0012), (0.0005, -0.0003), (0.0015, 0.0),
               (0.0032, -0.0001), (0.0062, 0.0), (0.0110, 0.0002), (0.0160, 0.0003)]
    tab = bmesh.new()
    rings = []
    for inset, h in profile:
        row = []
        for (d, z), (sd, sz) in outline:
            reach = math.hypot(math.radians(sd - d) * 0.0800, sz - z)
            k = min(inset / reach, 0.94)
            at, up = d + (sd - d) * k, z + (sz - z) * k
            row.append(tab.verts.new(_tab_point(at, up, _tab_height(max(at, 0.0)) + h)))
        rings.append(row)
    geo.grid_faces(tab, rings)
    # Both sides are zipped shut across the spine: the outline runs down one edge and back up the other.
    n = len(outline)
    for ring in (rings[0], rings[-1]):
        turned = ring[12:] + ring[:12]  # starts at the very tip of the round end
        for i in range((n - 1) // 2):
            quad = [turned[-i], turned[-i - 1], turned[i + 1], turned[i]] if i else [turned[-1], turned[1], turned[0]]
            if len({v.index if v.index >= 0 else id(v) for v in quad}) == len(quad):
                tab.faces.new(quad)
    centre = _tab_point(0.0, CLASP_Z, TAB_T + 0.0002)
    normal = Vector((0.0, -1.0, 0.32)).normalized()
    button = bmesh.new()
    geo.lathe(button, [(0.0, 0.0078), (0.0040, 0.0074), (0.0078, 0.0059), (0.0106, 0.0036), (0.0119, 0.0014),
                       (0.0112, -0.0004), (0.0, -0.0010)], centre, normal, n=24)
    return [geo.make_object("R5_ClaspTab", tab, mats["uniform"], rig.torso),
            geo.make_object("R5_ClaspButton", button, mats["gold"], rig.torso, subsurf=2)]


def build(mats, rig) -> list:
    return build_cape(mats, rig) + build_clasp(mats, rig)
