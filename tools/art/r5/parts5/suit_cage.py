"""Rest cage of the one-piece uniform: one closed quad skin over torso, sleeves and trouser legs.

The cage is sculpted once, in the A-pose, in the torso's rest coordinates. Topology:
  torso   48 columns; rows run up from the crotch line to the neck
  legs    each leg ring takes half the crotch-line ring (25 verts) and the crotch strip (7) = 32
  sleeves each sleeve ring takes the 24 verts round an opened 6 x 6 patch in the torso's side
suit_folds adds the cloth, suit_skin bends it into a pose.
"""

from __future__ import annotations

import math

import numpy as np

from bust import spec

N = 48  # torso columns, 0 at the front centre, 12 at the character's left side
HALF = N // 2
STRIP = 7
LEG_N = HALF + 1 + STRIP
ARM_N = 24
PATCH = 6
LOW_ROWS = 7  # rows between the crotch line and the belt
WAIST_ROWS = 15  # from there to the armholes: close enough for the folds above the belt
BELT_BOTTOM = 0.332
PATCH_Z = (0.428, 0.503)
LEG_RINGS = 34
LEG_PACE = 25.0 / LEG_RINGS  # blends along the leg are counted in 5.6 mm steps
ARM_RINGS = 25

# z: half width, front reach, back reach, superellipse power
TORSO = [
    (0.255, 0.108, 0.080, 0.079, 2.3),
    (0.275, 0.113, 0.095, 0.092, 2.4),
    (0.295, 0.115, 0.1020, 0.0975, 2.5),
    (0.315, 0.1160, 0.1062, 0.1017, 2.5),
    (0.334, 0.1175, 0.1090, 0.1035, 2.5),  # the cloth swells against the belt's lower edge: no air under it
    (0.342, 0.1115, 0.1035, 0.0975, 2.5),
    (0.350, 0.1070, 0.0990, 0.0930, 2.5),
    (0.367, 0.1030, 0.0970, 0.0920, 2.5),
    (0.420, 0.1000, 0.0920, 0.0890, 2.5),
    (0.470, 0.0970, 0.0855, 0.0850, 2.4),
    (0.505, 0.0820, 0.0740, 0.0730, 2.2),
    (0.525, 0.0620, 0.0620, 0.0600, 2.0),
    (0.538, 0.0520, 0.0530, 0.0530, 2.0),
]
# z: outer x, inner x, front reach, back reach (the smooth shape under the folds)
LEG = [
    (0.128, 0.129, 0.047, 0.044, 0.044),
    (0.148, 0.132, 0.0440, 0.049, 0.050),
    (0.162, 0.1365, 0.0315, 0.058, 0.058),
    (0.172, 0.1385, 0.0245, 0.065, 0.062),
    (0.182, 0.1390, 0.0190, 0.069, 0.065),
    (0.193, 0.1385, 0.0155, 0.071, 0.067),
    (0.210, 0.1360, 0.0130, 0.073, 0.069),
    (0.225, 0.1330, 0.0115, 0.076, 0.071),
    (0.240, 0.1300, 0.0090, 0.081, 0.073),
    (0.255, 0.1260, 0.0065, 0.087, 0.078),
    (0.280, 0.119, 0.002, 0.095, 0.091),
    (0.300, 0.116, 0.001, 0.101, 0.098),
]
# distance from the shoulder: half thickness, half depth, shift across the arm, shift back to the elbow.
# The last 5 cm run inside the glove cuff, whose narrowest radius is 44 mm.
ARM = [
    (0.000, 0.0400, 0.0440, -0.010, 0.0),
    (0.030, 0.0400, 0.0450, -0.009, 0.0030),
    (0.070, 0.0410, 0.0455, -0.006, 0.0075),
    (0.092, 0.0408, 0.0445, -0.002, 0.0085),
    (0.104, 0.0385, 0.0405, 0.0, 0.0080),
    (0.115, 0.0350, 0.0355, 0.0, 0.0066),
    (0.130, 0.0310, 0.0310, 0.0, 0.0043),
    (0.148, 0.0275, 0.0275, 0.0, 0.0016),
]
ARM_SPAN = 0.144


def smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def table(rows: list, x: float) -> np.ndarray:
    """Smooth curve through rows of (key, values...): monotone cubic, so it neither ripples nor kinks."""
    a = np.asarray(rows, float)
    key, val = a[:, 0], a[:, 1:]
    x = float(np.clip(x, key[0], key[-1]))
    h = np.diff(key)[:, None]
    d = np.diff(val, axis=0) / h
    m = np.vstack([d[:1], (d[:-1] * h[1:] + d[1:] * h[:-1]) / (h[1:] + h[:-1]), d[-1:]])
    limit = 3.0 * np.minimum(np.abs(np.vstack([d[:1], d])), np.abs(np.vstack([d, d[-1:]])))
    m = np.clip(m, -limit, limit)
    m[1:-1] = np.where(d[:-1] * d[1:] <= 0.0, 0.0, m[1:-1])
    k = int(np.clip(np.searchsorted(key, x) - 1, 0, len(key) - 2))
    t, w = (x - key[k]) / h[k, 0], h[k, 0]
    return ((1 + 2 * t) * (1 - t) ** 2 * val[k] + t * (1 - t) ** 2 * w * m[k] + t * t * (3 - 2 * t) * val[k + 1]
            + t * t * (t - 1) * w * m[k + 1])


def torso_point(z: float, angle: float) -> np.ndarray:
    width, front, back, power = table(TORSO, z)
    e = 2.0 / power
    s, c = math.sin(angle), math.cos(angle)
    reach = front * smooth(np.array(0.5 + c)) + back * (1.0 - smooth(np.array(0.5 + c)))
    return np.array([width * math.copysign(abs(s) ** e, s), -float(reach) * math.copysign(abs(c) ** e, c), z])


def leg_theta(k) -> np.ndarray:
    """Angle of leg column k: 0 forward, 90 outward, 180 backward; column 0 is the front centre."""
    return np.radians(-45.0 + 360.0 * np.asarray(k) / LEG_N)


def leg_point(z: float, theta: float) -> np.ndarray:
    outer, inner, front, back = table(LEG, z)
    s, c = math.sin(theta), math.cos(theta)
    e = 2.0 / 2.25
    y = front if c > 0 else back
    return np.array([(outer + inner) * 0.5 + (outer - inner) * 0.5 * math.copysign(abs(s) ** e, s),
                     -y * math.copysign(abs(c) ** e, c), z])


def arm_axes():
    """Rest direction of the arm, across (up and out) and forward."""
    a = math.radians(spec.A_POSE_ARM_DEG)
    axis = np.array([math.sin(a), -0.04, -math.cos(a)])
    axis /= np.linalg.norm(axis)
    front = np.array([0.0, -1.0, 0.0])
    front = front - axis * front.dot(axis)
    front /= np.linalg.norm(front)
    up = np.cross(axis, front)
    if up[2] < 0:
        up = -up
    return axis, up, front


def arm_theta(k) -> np.ndarray:
    """Angle of sleeve column k: 0 on top, 90 forward, 180 underneath (the armpit)."""
    return np.radians(360.0 * np.asarray(k) / ARM_N)


def arm_point(t: float, theta: float) -> np.ndarray:
    thick, depth, off, back = table(ARM, t)
    axis, up, front = arm_axes()
    return (np.array(spec.SHOULDER) + axis * t + up * (off + thick * math.cos(theta))
            + front * (depth * math.sin(theta) - back))


class Cage:
    """Vertices, quads and, per vertex, where on the uniform it lies."""

    def __init__(self) -> None:
        self.co: list = []
        self.faces: list = []
        self.torso: dict = {}  # (row, column) -> vertex
        self.leg = {1: [], -1: []}  # rings of vertex indices, ring 0 is the crotch line
        self.arm = {1: [], -1: []}  # ring 0 is the armhole
        self.strip: list = []

    def vert(self, p) -> int:
        self.co.append(np.asarray(p, float))
        return len(self.co) - 1

    def middle(self) -> list:
        """The vertices of the middle line from the bottom of the fly, under the crotch, to the belt's back."""
        return [self.torso[r, 0] for r in (2, 1, 0)] + self.strip[::-1] + [self.torso[r, HALF] for r in range(LOW_ROWS + 1)]


def _crotch_line(i: int) -> float:
    """Height of the lowest torso row: low at the crotch, high over the hip."""
    side = 0.5 - 0.5 * math.cos(2.0 * math.tau * i / N)
    return 0.2665 + 0.0335 * side


def _torso_rows() -> list:
    lo, hi = PATCH_Z
    rows = [lambda i, t=k / LOW_ROWS: _crotch_line(i) * (1 - t) + BELT_BOTTOM * t for k in range(LOW_ROWS)]
    for z in np.linspace(BELT_BOTTOM, lo, WAIST_ROWS + 1)[:-1]:
        rows.append(lambda i, z=z: z)
    for z in np.linspace(lo, hi, PATCH + 1):
        rows.append(lambda i, z=z: z)
    for z in (0.514, 0.524, 0.532, 0.540):
        rows.append(lambda i, z=z: z)
    return rows


PATCH_ROW = LOW_ROWS + WAIST_ROWS


def _hole(side: int) -> tuple[set, list, set]:
    """Interior verts, loop (from the top centre, over the front, down) and quads of an armhole."""
    mid = 12 if side > 0 else 36
    fwd = -1 if side > 0 else 1  # towards the front
    h = PATCH // 2
    lo = PATCH_ROW
    inner = {(r, mid + c) for r in range(lo + 1, lo + PATCH) for c in range(-h + 1, h)}
    quads = {(r, mid + c) for r in range(lo, lo + PATCH) for c in range(-h, h)}
    loop = [(lo + PATCH, mid + fwd * c) for c in range(0, h)]
    loop += [(lo + PATCH - r, mid + fwd * h) for r in range(0, PATCH)]
    loop += [(lo, mid + fwd * c) for c in range(h, -h, -1)]
    loop += [(lo + r, mid - fwd * h) for r in range(0, PATCH)]
    loop += [(lo + PATCH, mid + fwd * c) for c in range(-h, 0)]
    return inner, loop, quads


def build() -> Cage:
    cage = Cage()
    rows = _torso_rows()
    holes = {s: _hole(s) for s in (1, -1)}
    skip = holes[1][0] | holes[-1][0]
    open_quads = holes[1][2] | holes[-1][2]
    for r, z in enumerate(rows):
        for i in range(N):
            if (r, i) not in skip:
                cage.torso[r, i] = cage.vert(torso_point(z(i), math.tau * i / N))
    for r in range(len(rows) - 1):
        for i in range(N):
            if (r, i) not in open_quads:
                k = (i + 1) % N
                cage.faces.append([cage.torso[r, i], cage.torso[r, k], cage.torso[r + 1, k], cage.torso[r + 1, i]])
    _neck_cap(cage, len(rows) - 1)
    _legs(cage)
    _arms(cage, holes)
    cage.rows = len(rows)
    cage.co = np.array(cage.co)
    cage.faces = np.array(cage.faces)
    _relax(cage)
    return cage


def _neck_cap(cage: Cage, top: int) -> None:
    """A flat grid of quads over the neck, hidden in the collar: strips between left and right."""
    prev = [cage.torso[top, i] for i in range(N)]
    for scale in (0.8, 0.5, 0.2):
        ring = [cage.vert(cage.co[v] * [scale, scale, 1.0] + [0, 0, 0.002]) for v in prev]
        for i in range(N):
            k = (i + 1) % N
            cage.faces.append([prev[i], prev[k], ring[k], ring[i]])
        prev = ring
    for i in range(HALF - 1):
        cage.faces.append([prev[i], prev[i + 1], prev[N - 2 - i], prev[N - 1 - i]])


def _legs(cage: Cage) -> None:
    front, back = cage.torso[0, 0], cage.torso[0, HALF]
    a, b = cage.co[front], cage.co[back]
    for k in range(STRIP):  # from the back to the front, as the leg ring runs
        t = (k + 1) / (STRIP + 1)
        p = b * (1 - t) + a * t
        p = np.array([0.0, p[1], p[2] - 0.0030 * math.sin(math.pi * t) ** 0.6])
        cage.strip.append(cage.vert(p))
    for side in (1, -1):
        ring = [cage.torso[0, (side * i) % N] for i in range(HALF + 1)] + cage.strip
        cage.leg[side].append(ring)
        start = np.array([cage.co[v] for v in ring])
        for j in range(1, LEG_RINGS + 1):
            t = j / LEG_RINGS
            level = 0.268 + (0.128 - 0.268) * t
            keep = max(1.0 - j * LEG_PACE / 12.0, 0.0) ** 1.3
            blend = float(smooth(np.array(j * LEG_PACE / 6.0)))
            new = []
            for k in range(LEG_N):
                z = level + (start[k][2] - 0.268) * keep
                p = leg_point(z, float(leg_theta(k)))
                drop = np.array([start[k][0] * side, start[k][1], z])
                p = drop * (1 - blend) + p * blend
                new.append(cage.vert(p * [side, 1, 1]))
            prev = cage.leg[side][-1]
            for k in range(LEG_N):
                n = (k + 1) % LEG_N
                quad = [prev[k], new[k], new[n], prev[n]]
                cage.faces.append(quad if side > 0 else quad[::-1])
            cage.leg[side].append(new)


def _arms(cage: Cage, holes: dict) -> None:
    for side in (1, -1):
        ring = [cage.torso[key] for key in holes[side][1]]
        cage.arm[side].append(ring)
        start = np.array([cage.co[v] for v in ring]) * [side, 1, 1]
        for j in range(1, ARM_RINGS + 1):
            t = 0.004 + ARM_SPAN * j / ARM_RINGS
            blend = float(smooth(np.array((j + 0.5) / 6.0)))
            new = []
            for k in range(ARM_N):
                p = arm_point(t, float(arm_theta(k)))
                p = start[k] * (1 - blend) + p * blend
                new.append(cage.vert(p * [side, 1, 1]))
            prev = cage.arm[side][-1]
            for k in range(ARM_N):
                n = (k + 1) % ARM_N
                quad = [prev[k], prev[n], new[n], new[k]]
                cage.faces.append(quad if side > 0 else quad[::-1])
            cage.arm[side].append(new)


def edges(faces: np.ndarray) -> np.ndarray:
    e = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 3]], faces[:, [3, 0]]])
    return np.unique(np.sort(e, axis=1), axis=0)


def laplacian(co: np.ndarray, edge: np.ndarray, weight: np.ndarray, times: int, step: float = 0.5) -> np.ndarray:
    """Moves each vertex towards the mean of its neighbours, scaled by weight."""
    degree = np.bincount(edge.ravel(), minlength=len(co)).astype(float)
    co = co.copy()
    for _ in range(times):
        total = np.zeros_like(co)
        np.add.at(total, edge[:, 0], co[edge[:, 1]])
        np.add.at(total, edge[:, 1], co[edge[:, 0]])
        mean = total / degree[:, None]
        co += (mean - co) * (weight * step)[:, None]
    return co


def _relax(cage: Cage) -> None:
    """Melts the joins: armholes and hips become one soft surface."""
    weight = np.zeros(len(cage.co))
    for side in (1, -1):
        for j, ring in enumerate(cage.arm[side][:9]):
            weight[ring] = np.maximum(weight[ring], 1.0 - j / 9.0)
        for j, ring in enumerate(cage.leg[side][:12]):
            weight[ring] = np.maximum(weight[ring], 0.9 * max(1.0 - j * LEG_PACE / 9.0, 0.0))
    for (r, i), v in cage.torso.items():
        if r < 5:
            weight[v] = max(weight[v], 0.8 * (1.0 - r / 5.0))
        for mid in (12, 36):
            d = max(abs(i - mid) - 3, abs(r - PATCH_ROW - 3) - 3)
            if d < 4:
                weight[v] = max(weight[v], 1.0 - max(d, 0) / 4.0)
    weight[cage.strip] *= 0.5
    cage.edge = edges(cage.faces)
    cage.co = laplacian(cage.co, cage.edge, weight, 10)


def normals(co: np.ndarray, faces: np.ndarray) -> np.ndarray:
    a, b, c, d = (co[faces[:, k]] for k in range(4))
    n = np.cross(c - a, d - b)
    out = np.zeros_like(co)
    for k in range(4):
        np.add.at(out, faces[:, k], n)
    return out / np.maximum(np.linalg.norm(out, axis=1), 1e-12)[:, None]
