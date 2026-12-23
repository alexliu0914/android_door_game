"""The R4A head: one quad cage with edge loops round the eye sockets and the mouth, subdivided
once and then shaped vertex by vertex, with eyeballs, a mouth cavity, teeth, tongue and brows.

All coordinates are relative to the head centre: +Z up, the face looks along -Y.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

from . import geo, spec
from . import mats as materials

N = 64  # columns round the head
M = 48  # rows from crown to chin


@dataclass
class Style:
    name: str = "A"
    centre: tuple = (0.0, -0.036, 0.640)
    radius: tuple = (0.129, 0.133, 0.110)
    cheek: float = 0.007  # how far the cheeks swell
    cheek_at: tuple = (0.066, -0.040)
    jaw: float = 0.05  # widening of the lower half
    chin: float = 0.004
    eye_x: float = 0.0590
    eye_z: float = -0.004
    eye_w: float = 0.0270  # half width
    eye_h: float = 0.0335  # half height
    eye_tilt: float = 4.0  # degrees, outer corner up
    eye_lid: float = 0.10  # how much the upper lid is cut towards the nose
    eye_square: float = 0.86
    iris: float = 0.90  # iris radius over eye half width
    iris_shift: tuple = (-0.06, -0.03)  # towards the nose and down, in eye half sizes
    brow_in: tuple = (0.019, 0.031)
    brow_out: tuple = (0.088, 0.053)
    brow_arch: float = 0.004
    brow_thick: float = 0.0165
    brow_taper: float = 0.62
    mouth_z: float = -0.058
    mouth_w: float = 0.043
    mouth_corner: float = 0.010  # corners above the middle of the upper lip
    mouth_open: float = 0.036
    mouth_round: float = 2.2
    smirk: float = 0.0  # one corner higher
    nose_z: float = -0.036
    nose: float = 0.0100
    nose_r: float = 0.0094
    smile_muscle: float = 0.0035
    tongue: float = 1.0
    sq_p: float = 2.0  # superellipsoid exponents: round the head, and from crown to chin
    sq_q: float = 2.0
    eye_scale: float = 0.972  # the eyeball surface as a fraction of the head's size
    eye_dome: float = 0.0016
    eye_rings: tuple = ((0.94, 0.0016, 1), (0.965, 0.0044, 1), (1.12, 0.0100, 0))
    lash_top: float = 0.0  # extra lash width over the top of the eye
    brow_depth: float = 0.0042
    nose_blush: float = 0.0
    eye_dish: float = 0.0020
    lash_from: float = 0.13
    nose_bridge: float = 0.0012
    chin_r: tuple = (0.030, 0.020)
    cheek_r: tuple = (0.040, 0.036)
    # R5: the lash is its own tapered strip. (half width over the middle, half width at the tips,
    # how far past the horizontal it runs at the outer and at the inner end, in radians)
    lash: tuple = (0.00165, 0.00030, 0.32, 0.14)
    eye_inset: float = 0.0009  # the eyeball surface lies this far under the finished face
    nose_fillet: float = 0.0  # above 0 the nose is a ball with clear sides, not a soft swelling
    nose_round: float = 1.0  # below 1 the ball has steeper sides
    brow_lift: float = 0.0012
    brow_flat: float = 1.0  # depth of the brow's nose end as a share of its full depth
    brow_blunt: float = 1.0  # below 1 the brow's ends round off over a shorter stretch
    mouth_wrap: float = 0.0  # how far the corners of the mouth lie behind where the bare head has them
    lip_break: float = 0.0  # the small step under the lower lip and the chin below it
    # R5: the filled mouth: (recess of its middle behind the lips, recess of the tongue's middle, how much
    # further back the tongue's edge lies, how far to the sides that reaches, recess of the inside at the corners,
    # how far to the sides its middle reaches)
    mouth_fill: tuple = ()
    nose_gloss: float = 0.0  # above 0 the ball of the nose carries a small clear highlight
    wrap_hold: tuple = (1.0, 2.6)  # where the wrap starts to fade outside the mouth and where it ends
    extra: dict = field(default_factory=dict)


def smooth(edge0: float, edge1: float, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def front_y(st: Style, x: float, z: float, scale: float = 1.0) -> float:
    rx, ry, rz = (r * scale for r in st.radius)
    p, q = st.sq_p, st.sq_q
    s = max(1.0 - abs(z / rz) ** q, 0.0) ** (p / q) - abs(x / rx) ** p
    return -ry * max(s, 0.0) ** (1.0 / p)


def level_np(st: Style, x, y, z):
    rx, ry, rz = st.radius
    p, q = st.sq_p, st.sq_q
    a = np.abs(x / rx) ** p + np.abs(y / ry) ** p
    return a ** (q / p) + np.abs(z / rz) ** q


def normal_np(st: Style, x, y, z):
    rx, ry, rz = st.radius
    p, q = st.sq_p, st.sq_q
    a = np.abs(x / rx) ** p + np.abs(y / ry) ** p + 1e-12
    k = a ** (q / p - 1.0)
    n = np.stack([k * np.abs(x / rx) ** (p - 1.0) * np.sign(x) / rx,
                  k * np.abs(y / ry) ** (p - 1.0) * np.sign(y) / ry,
                  np.abs(z / rz) ** (q - 1.0) * np.sign(z) / rz], axis=-1)
    return n / (np.linalg.norm(n, axis=-1, keepdims=True) + 1e-12)


def normal_at(st: Style, p) -> Vector:
    return Vector(normal_np(st, np.array([p[0]]), np.array([p[1]]), np.array([p[2]]))[0])


def base_point(st: Style, az: float, th: float, scale: float = 1.0) -> Vector:
    """The head's base surface; az from the front towards +X, th from the crown."""
    rx, ry, rz = (r * scale for r in st.radius)
    p, q = st.sq_p, st.sq_q
    rho = (abs(math.sin(az) / rx) ** p + abs(math.cos(az) / ry) ** p) ** (-1.0 / p)
    h = abs(math.sin(th)) ** (2.0 / q)
    c = math.cos(th)
    return Vector((rho * h * math.sin(az), -rho * h * math.cos(az),
                   rz * math.copysign(abs(c) ** (2.0 / q), c)))


# --- outlines -------------------------------------------------------------------------------


def eye_outline(st: Style, side: int, phi: float) -> tuple[float, float]:
    if side < 0:
        phi = math.pi - phi  # the mirrored eye, so the loop keeps its winding
    c, s = math.cos(phi), math.sin(phi)
    e = st.eye_square
    x = st.eye_w * math.copysign(abs(c) ** e, c)
    z = st.eye_h * math.copysign(abs(s) ** e, s)
    if s > 0.0:
        # The upper lid drops towards the nose, which is what makes the look determined.
        inner = 0.5 - 0.5 * x / st.eye_w
        z *= 1.0 - st.eye_lid * (0.35 + 0.65 * inner)
    t = math.radians(st.eye_tilt)
    x, z = x * math.cos(t) - z * math.sin(t), x * math.sin(t) + z * math.cos(t)
    return x * side, z


def mouth_outline(st: Style, phi: float) -> tuple[float, float]:
    c, s = math.cos(phi), math.sin(phi)
    x = st.mouth_w * math.copysign(abs(c) ** 0.85, c)
    u = abs(x) / st.mouth_w
    corner = st.mouth_corner * (1.0 + st.smirk * math.copysign(1.0, x) * u)
    if s >= 0.0:
        z = corner * u**1.6
    else:
        z = corner * u**1.6 - st.mouth_open * (1.0 - u**st.mouth_round) ** 0.62
    return x, z


# --- the cage -------------------------------------------------------------------------------


def _square_angle(u: float, v: float) -> float:
    """Even angles along the edge of a square, so the hole's vertices spread evenly."""
    if abs(u) >= abs(v):
        a = math.pi / 4.0 * (v / u if u else 0.0)
        return a if u > 0 else a + math.pi
    a = math.pi / 2.0 - math.pi / 4.0 * (u / v)
    return a if v > 0 else a + math.pi


def _mouth_angle(u: float, v: float) -> float:
    """The block's upper corners land on the corners of the mouth, so the rows above it follow the
    upper lip and no cell has to bend round the sharp tips (that folded the skin into a crease)."""
    a = _square_angle(u, v)
    quarter = math.pi / 4.0
    if quarter <= a <= 3.0 * quarter:
        return (a - quarter) * 2.0
    if a > 3.0 * quarter:
        a -= math.tau
    return -math.pi / 2.0 + (a + math.pi / 2.0) * 2.0 / 3.0


class Hole:
    def __init__(self, st: Style, centre, half, outline, cell: float, anchor=None):
        self.centre = centre  # (x, z) the outline is measured from
        self.anchor = anchor or centre  # where the block of removed cells is centred
        self.a, self.b = half  # half size in cells
        self.outline = outline
        self.cell = cell
        self.angle = _square_angle  # where on the outline a vertex of the block's edge goes
        self.ic = self.jc = 0
        self.margin = 0.0024  # the cage loop runs this far outside the outline: a support loop
        self.shift = (0.0, 0.0)  # outline centre minus anchor, set by callers that offset it

    def normal(self, phi: float) -> tuple[float, float]:
        """Out of the hole, square to its outline, averaged over a short stretch."""
        (ax, az), (bx, bz) = self.outline(phi - 0.10), self.outline(phi + 0.10)
        tx, tz = bx - ax, bz - az
        length = math.hypot(tx, tz) or 1.0
        nx, nz = tz / length, -tx / length
        ox, oz = self.outline(phi)
        if nx * (ox - self.shift[0]) + nz * (oz - self.shift[1]) < 0.0:
            nx, nz = -nx, -nz
        return nx, nz

    def locate(self, grid) -> None:
        best = None
        for j in range(1, M):
            for i in list(range(0, N // 4)) + list(range(3 * N // 4, N)):
                p = grid[j][i]
                d = (p[0] - self.anchor[0]) ** 2 + (p[2] - self.anchor[1]) ** 2
                if best is None or d < best[0]:
                    best = (d, i, j)
        self.ic, self.jc = best[1], best[2]

    def uv(self, i: int, j: int) -> tuple[float, float]:
        di = (i - self.ic + N // 2) % N - N // 2
        return di / self.a, -(j - self.jc) / self.b

    def inside_cell(self, i: int, j: int) -> bool:
        di = (i - self.ic + N // 2) % N - N // 2
        dj = j - self.jc
        return -self.a <= di < self.a and -self.b <= dj < self.b

    def beyond(self, i: int, j: int) -> float:
        di = abs((i - self.ic + N // 2) % N - N // 2)
        dj = abs(j - self.jc)
        return max(di - self.a, dj - self.b)

    def boundary(self) -> list[tuple[int, int]]:
        """Grid vertices on the edge of the hole, counter-clockwise seen from the front."""
        a, b = self.a, self.b
        out = []
        for di in range(-a, a):
            out.append((di, b))
        for dj in range(b, -b, -1):
            out.append((a, dj))
        for di in range(a, -a, -1):
            out.append((di, -b))
        for dj in range(-b, b):
            out.append((-a, dj))
        return [((self.ic + di) % N, self.jc + dj) for di, dj in out]


def _edge_loop(bm, st: Style, hole: Hole, loop) -> list:
    """The hole's true edge on the face, joined to the cage loop just outside it."""
    edge = []
    for i, j in hole.boundary():
        ox, oz = hole.outline(hole.angle(*hole.uv(i, j)))
        x, z = hole.centre[0] + ox - hole.shift[0], hole.centre[1] + oz - hole.shift[1]
        edge.append(bm.verts.new((x, front_y(st, x, z), z)))
    n = len(loop)
    for k in range(n):
        bm.faces.new((loop[k], loop[(k + 1) % n], edge[(k + 1) % n], edge[k]))
    return edge


def _grid(st: Style):
    rx, ry, rz = st.radius
    grid = [None] * (M + 1)
    for j in range(1, M):
        th = math.pi * j / M
        row = []
        for i in range(N):
            az = math.tau * i / N
            row.append(base_point(st, az, th))
        grid[j] = row
    return grid


def _warp(st: Style, grid, holes) -> None:
    """Pulls the hole's edge onto the outline and eases the two rings round it, which turns the
    rows and columns there into loops round the feature."""
    for hole in holes:
        hole.locate(grid)
    for hole in holes:
        for j in range(1, M):
            for i in range(N):
                k = hole.beyond(i, j)
                if k < 0 or k > 3:
                    continue
                # Where two features are close, a vertex belongs to the nearer one only.
                if any(other is not hole and other.beyond(i, j) < k for other in holes):
                    continue
                p = grid[j][i]
                if p.y > -0.02:
                    continue
                u, v = hole.uv(i, j)
                phi = hole.angle(u, v)
                ox, oz = hole.outline(phi)
                ox, oz = ox - hole.shift[0], oz - hole.shift[1]
                length = math.hypot(ox, oz) or 1.0
                away = k * hole.cell
                # The support loop is offset square to the edge; along the centre line it would
                # nearly touch the long flat lip beside the mouth corners.
                nx, nz = hole.normal(phi)
                tx = hole.centre[0] + ox + ox / length * away + nx * hole.margin
                tz = hole.centre[1] + oz + oz / length * away + nz * hole.margin
                w = 1.0 - float(smooth(0.0, 3.0, k))
                x = p.x + (tx - p.x) * w
                z = p.z + (tz - p.z) * w
                grid[j][i] = Vector((x, front_y(st, x, z), z))


def _relax(st: Style, grid, holes, rounds: int = 160) -> None:
    """Evens out the cage between the holes, on the surface. The warp alone folds rows over each
    other beside the mouth corners and under the lower lip, which showed as creases."""
    co = np.array([[tuple(p) for p in grid[j]] for j in range(1, M)])
    free = np.array([[all(h.beyond(i, j) > 0 for h in holes)
                      for i in range(N)] for j in range(1, M)])
    free[0] = free[-1] = False
    free &= co[:, :, 1] < 0.03
    for _ in range(rounds):
        mean = (np.roll(co, 1, 1) + np.roll(co, -1, 1)) * 0.25
        mean[1:-1] += (co[:-2] + co[2:]) * 0.25
        mean = on_base(st, mean.reshape(-1, 3)).reshape(co.shape)
        co = np.where(free[:, :, None], co + (mean - co) * 0.8, co)
    for j in range(1, M):
        grid[j] = [Vector(p) for p in co[j - 1]]


def build_cage(st: Style) -> tuple[bmesh.types.BMesh, list[Hole]]:
    """Materials: 0 skin, 1 lash, 2 mouth."""
    grid = _grid(st)
    rx, _, rz = st.radius
    cell = math.tau / N * rx * 0.9
    eyes = [Hole(st, (side * st.eye_x, st.eye_z), (2, 3),
                 (lambda phi, side=side: eye_outline(st, side, phi)), cell) for side in (1, -1)]
    mid = st.mouth_corner * 0.5 - st.mouth_open * 0.5
    mouth = Hole(st, (0.0, st.mouth_z + mid), (4, 2),
                 lambda phi: mouth_outline(st, phi), cell)
    mouth.shift = (0.0, mid)
    mouth.angle = _mouth_angle
    holes = [*eyes, mouth]
    _warp(st, grid, holes)
    _relax(st, grid, holes)

    bm = bmesh.new()
    skin = bm.verts.layers.float.new("skin")
    verts = [None] + [[bm.verts.new(p) for p in grid[j]] for j in range(1, M)]
    for j in range(1, M - 1):
        for i in range(N):
            if any(h.inside_cell(i, j) for h in holes):
                continue
            k = (i + 1) % N
            bm.faces.new((verts[j][i], verts[j][k], verts[j + 1][k], verts[j + 1][i]))
    geo.cap(bm, verts[1], (0.0, 0.0, rz), flip=True)
    geo.cap(bm, verts[M - 1], (0.0, 0.0, -rz))
    for v in bm.verts:
        v[skin] = 1.0

    inward = Vector((0.0, 1.0, 0.0))
    for hole in eyes:
        loop = _edge_loop(bm, st, hole, [verts[j][i] for i, j in hole.boundary()])
        centre = Vector((hole.centre[0], front_y(st, *hole.centre), hole.centre[1]))
        _rings(bm, loop, centre, inward, list(st.eye_rings), upper_only=True, lash_top=st.lash_top, st_lash=st.lash_from,
               project=(lambda x, z: front_y(st, x, z)) if st.extra.get("flush") else None,
               span=st.eye_h)
    loop = _edge_loop(bm, st, mouth, [verts[j][i] for i, j in mouth.boundary()])
    # Held firm, so the skin stays flush up to the lips and does not sink into the narrow corners.
    crease = bm.edges.layers.float.new("crease_edge")
    for k, vert in enumerate(loop):
        bm.edges.get((vert, loop[(k + 1) % len(loop)]))[crease] = 0.62
    centre = Vector((0.0, front_y(st, 0.0, st.mouth_z - st.mouth_open * 0.4),
                     st.mouth_z - st.mouth_open * 0.4))
    last = _rings(bm, loop, centre, inward, [(0.985, 0.0022, 2), (1.00, 0.0090, 2), (1.10, 0.0200, 2),
                                             (0.80, 0.0330, 2)],
                  floor=lambda x, z: front_y(st, x, max(z, -rz * 0.93)))
    geo.cap(bm, last, centre + inward * 0.036, flip=True, mat=2)
    # The back of the crown is never seen inside the helmet.
    hidden = [f for f in bm.faces if all(v.co.y > 0.012 and v.co.z > -0.035 for v in f.verts)]
    bmesh.ops.delete(bm, geom=hidden, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    return bm, holes


def _rings(bm, loop, centre: Vector, inward: Vector, steps, upper_only: bool = False,
           lash_top: float = 0.0, span: float = 0.03, st_lash: float = 0.13, project=None, floor=None):
    """Rings going into the head from a hole's edge. steps: (scale, depth, material)."""
    prev = loop
    n = len(loop)
    for scale, depth, mat in steps:
        ring = []
        for vert in loop:
            offset = vert.co - centre
            offset.y *= 0.35
            grow, sink = scale, depth
            if upper_only and scale < 1.0 and offset.z < 0.0:
                # The lower lid is thin: a deep wall there reads as a dark ring under the eye.
                low = min(-offset.z / 0.02, 1.0)
                grow = scale + (0.99 - scale) * low
                sink = depth * (1.0 - 0.45 * low)
            if upper_only and scale < 1.0 and offset.z > 0.0 and lash_top:
                # The lash line is widest over the middle of the eye.
                grow = scale - lash_top * min(offset.z / span, 1.0) ** 1.5 * (scale / steps[0][0])
            point = centre + offset * grow + inward * sink
            if project is not None:
                # Keep the ring on the curve of the face, so the lid never stands proud of it.
                flat = centre + (vert.co - centre) * grow
                point = Vector((flat.x, project(flat.x, flat.z) + sink, flat.z))
            if floor is not None:
                # The face falls away towards the chin: the lining must stay behind it there.
                point.y = max(point.y, floor(point.x, point.z) + min(sink, 0.012))
            ring.append(bm.verts.new(point))
        for k in range(n):
            a, b = k, (k + 1) % n
            face = bm.faces.new((prev[a], prev[b], ring[b], ring[a]))
            index = mat
            if upper_only and mat == 1:
                # The lash line runs over the top of the eye only and thins out at its ends.
                mid = (loop[a].co.z + loop[b].co.z) * 0.5 - centre.z
                index = 1 if mid > span * st_lash else 0
            face.material_index = index
        prev = ring
    return prev


# --- shaping --------------------------------------------------------------------------------


def on_base(st: Style, co: np.ndarray) -> np.ndarray:
    """Points moved along the ray from the centre onto the base surface."""
    level = level_np(st, co[:, 0], co[:, 1], co[:, 2])
    return co * (np.maximum(level, 1e-6) ** (-1.0 / st.sq_q))[:, None]


def _bump(x, z, cx, cz, sx, sz):
    return np.exp(-(((x - cx) / sx) ** 2 + ((z - cz) / sz) ** 2))


def shape(st: Style, co: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Moves the subdivided vertices: cheeks, chin, jaw, nose, smile muscles, eye dishes.
    Returns the new coordinates and a blush weight per vertex."""
    rx, ry, rz = st.radius
    x, y, z = co[:, 0], co[:, 1], co[:, 2]
    level = level_np(st, x, y, z)
    surface = smooth(0.80, 0.94, level) * smooth(0.0, -0.03, y)
    normal = normal_np(st, x, y, z)

    ax = np.abs(x)
    cx, cz = st.cheek_at
    lift = st.cheek * _bump(ax, z, cx, cz, *st.cheek_r)
    lift += st.chin * _bump(x, z, 0.0, -0.092, *st.chin_r)
    rho2 = (x / st.nose_r) ** 2 + ((z - st.nose_z) / (st.nose_r * 0.92)) ** 2
    if st.nose_fillet > 0.0:
        # A ball standing out of the face, with a small fillet where it meets it.
        f = st.nose_fillet
        ball = np.logaddexp(0.0, (1.0 - rho2) / f) / np.logaddexp(0.0, 1.0 / f)
        lift += st.nose * ball**st.nose_round
    else:
        lift += st.nose * np.exp(-rho2)
    lift += st.nose_bridge * _bump(x, z, 0.0, st.nose_z + 0.014, 0.010, 0.018)
    # Smile muscles: a small rise outside and above each corner of the mouth.
    lift += st.smile_muscle * _bump(ax, z, st.mouth_w + 0.012, st.mouth_z + st.mouth_corner + 0.008,
                                    0.014, 0.014)
    # A shallow dish round each eye, so the eyes sit in the face and not on it.
    lift -= st.eye_dish * _bump(ax, z, st.eye_x, st.eye_z, st.eye_w * 1.7, st.eye_h * 1.5)
    lift += 0.0022 * _bump(ax, z, st.eye_x - 0.004, st.eye_z + st.eye_h + 0.016, 0.034, 0.010)
    # The lips: a soft rim round the mouth.
    lift += 0.0016 * _bump(x, z, 0.0, st.mouth_z - st.mouth_open * 0.45, st.mouth_w * 1.25,
                           st.mouth_open * 0.95)
    out = co + normal * (lift * surface)[:, None]
    if st.mouth_wrap or st.lip_break:
        # Straight back or forward only, so nothing moves in the front view.
        level_z = np.exp(-(((z - (st.mouth_z - 0.016)) / 0.031) ** 4))
        back = st.mouth_wrap * smooth(0.05, 0.90, ax / st.mouth_w) * smooth(
            st.wrap_hold[1], st.wrap_hold[0], ax / st.mouth_w) * level_z
        low = st.mouth_z - st.mouth_open
        back += st.lip_break * (_bump(x, z, 0.0, low - 0.0085, 0.022, 0.0050)
                                - 0.7 * _bump(x, z, 0.0, low + 0.0005, 0.020, 0.0045)
                                - 0.7 * _bump(x, z, 0.0, st.mouth_z + 0.002, 0.016, 0.0045))
        out[:, 1] += back * surface
    # A fuller jaw: the lower half is wider than an ellipsoid.
    widen = 1.0 + st.jaw * smooth(0.02, -0.07, z) * smooth(0.06, -0.06, y)
    out[:, 0] *= widen
    blush = _bump(ax, z, cx + 0.004, cz + 0.004, 0.026, 0.017) * smooth(0.0, -0.05, y)
    blush = blush + st.nose_blush * _bump(x, z, 0.0, st.nose_z - 0.001, st.nose_r * 1.05,
                                          st.nose_r * 0.95) * smooth(0.0, -0.05, y)
    return out, blush


def finished_y(st: Style, x: np.ndarray, z: np.ndarray, rounds: int = 12) -> np.ndarray:
    """The depth of the finished face at final (x, z), found by stepping back through shape()."""
    u, v = x.copy(), z.copy()
    for _ in range(rounds):
        co = np.stack([u, np.array([front_y(st, a, b) for a, b in zip(u, v)]), v], axis=1)
        out, _ = shape(st, co)
        u, v = u + (x - out[:, 0]), v + (z - out[:, 2])
    return out[:, 1]


def surf(st: Style, x: float, z: float, lift: float = 0.0) -> tuple[Vector, Vector]:
    """A point on the finished face above (x, z), and the normal there."""
    co = np.array([[x, front_y(st, x, z), z]])
    out, _ = shape(st, co)
    p = Vector(out[0])
    n = normal_at(st, p)
    return p + n * lift, n


def _glossy_skin(mats):
    """The skin with a smoother surface where the "gloss" weight says: a small highlight on the nose."""
    if "skin_face" in mats:
        return mats["skin_face"]
    material = mats["skin"]
    if not material.name.startswith("R3_Clay"):
        material = material.copy()
        material.name = "R5_SkinFace"
        tree = material.node_tree
        node = tree.nodes["Principled BSDF"]
        weight = tree.nodes.new("ShaderNodeAttribute")
        weight.attribute_name = "gloss"
        for name, value in (("Coat Weight", 0.45), ("Coat Roughness", 0.24)):
            socket = node.inputs[name]
            blend = tree.nodes.new("ShaderNodeMapRange")
            blend.inputs["To Min"].default_value = socket.default_value
            blend.inputs["To Max"].default_value = value
            if socket.is_linked:
                tree.links.new(socket.links[0].from_socket, blend.inputs["To Min"])
            tree.links.new(weight.outputs["Fac"], blend.inputs["Value"])
            tree.links.new(blend.outputs["Result"], socket)
    mats["skin_face"] = material
    return material


def build_head(st: Style, mats, matrix: Matrix, cage_only: bool = False):
    bm, holes = build_cage(st)
    cage = bpy.data.meshes.new("R4A_HeadCage")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(cage)
    bm.free()
    for name in ("skin", "lash", "mouth"):
        cage.materials.append(mats[name])
    obj = bpy.data.objects.new("R4A_HeadCage", cage)
    bpy.context.scene.collection.objects.link(obj)
    if cage_only:
        obj.matrix_world = matrix @ Matrix.Translation(st.centre)
        return obj
    mod = obj.modifiers.new("Subdivision", "SUBSURF")
    mod.levels = mod.render_levels = 3
    fine = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(obj)
    count = len(fine.vertices)
    co = np.zeros(count * 3, dtype=np.float32)
    fine.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3).astype(np.float64)
    # Subdivision sinks the skin by different amounts where the cage is uneven, which showed as
    # faint creases. The skin goes back onto the exact base surface; only the last millimetres
    # before the lids and lips keep the subdivided rounding.
    skin = np.zeros(count, dtype=np.float32)
    fine.attributes["skin"].data.foreach_get("value", skin)
    keep = smooth(0.35, 1.0, skin.astype(np.float64))[:, None]
    co = co + (on_base(st, co) - co) * keep
    co, blush = shape(st, co)
    fine.vertices.foreach_set("co", co.astype(np.float32).ravel())
    attr = fine.attributes.new("blush", "FLOAT", "POINT")
    attr.data.foreach_set("value", blush.astype(np.float32))
    if st.nose_gloss:
        rho = np.hypot(co[:, 0], co[:, 2] - st.nose_z) / st.nose_r
        gloss = st.nose_gloss * smooth(1.05, 0.55, rho) * (co[:, 1] < 0.0)
        fine.attributes.new("gloss", "FLOAT", "POINT").data.foreach_set("value", gloss.astype(np.float32))
        fine.materials[0] = _glossy_skin(mats)
    fine.shade_smooth()
    head = bpy.data.objects.new("R4A_Head", fine)
    bpy.context.scene.collection.objects.link(head)
    head.matrix_world = matrix @ Matrix.Translation(st.centre)
    return head


# --- eyes, mouth and brows --------------------------------------------------------------------

EYE_BOX = 1.42  # the eyeball patch and its texture reach this far past the eye's half sizes


def build_eyes(st: Style, mats, matrix: Matrix):
    out = []
    place = matrix @ Matrix.Translation(st.centre)
    for side in (1, -1):
        bm = bmesh.new()
        uv = bm.loops.layers.uv.new("UVMap")
        steps = 28
        k = np.linspace(-1.0, 1.0, steps + 1)
        gx, gz = np.meshgrid(side * st.eye_x + k * st.eye_w * EYE_BOX, st.eye_z + k * st.eye_h * EYE_BOX)
        depth = finished_y(st, gx.ravel(), gz.ravel()).reshape(gx.shape)
        rows = []
        for j in range(steps + 1):
            row = []
            for i in range(steps + 1):
                u, v = i / steps, j / steps
                x = side * st.eye_x + (u - 0.5) * 2.0 * st.eye_w * EYE_BOX
                z = st.eye_z + (v - 0.5) * 2.0 * st.eye_h * EYE_BOX
                # The cornea: a low dome over the iris.
                ix = side * st.eye_x + st.iris_shift[0] * st.eye_w * side
                iz = st.eye_z + st.iris_shift[1] * st.eye_h
                dome = st.eye_dome * math.exp(-(((x - ix) ** 2 + (z - iz) ** 2) / (st.eye_w * 0.8) ** 2))
                y = depth[j, i] + st.eye_inset - dome
                # Past the lids the patch sinks, so it can never show through the skin.
                far = max(abs(x - side * st.eye_x) / st.eye_w, abs(z - st.eye_z) / st.eye_h)
                y += 0.006 * float(smooth(1.16, 1.40, far))
                vert = bm.verts.new((x, y, z))
                row.append((vert, (u, v)))
            rows.append(row)
        for j in range(steps):
            for i in range(steps):
                quad = (rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i])
                # Only what the lids frame, or the patch shows in the corner of the mouth.
                far = min(max(abs(q[1][0] - 0.5), abs(q[1][1] - 0.5)) for q in quad) * 2.0 * EYE_BOX
                if far > 1.16:
                    continue
                face = bm.faces.new([q[0] for q in quad])
                for loop, q in zip(face.loops, quad):
                    loop[uv].uv = q[1]
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R4A_Eye_{tag}", bm, mats[f"eye_{tag}"], place, subsurf=1))
    return out


def build_lashes(st: Style, mats, matrix: Matrix):
    """The upper lash line: a slim strip along the lid, widest over the eye and running out to a
    rounded point at each end. Its inner half lies over the eyeball, its outer half on the lid."""
    place = matrix @ Matrix.Translation(st.centre)
    out = []
    wide, tip, past_out, past_in = st.lash
    count = 40
    for side in (1, -1):
        line = []
        for k in range(count + 1):
            # Angles measured from the outer corner over the top to the nose side.
            a = -past_out + (math.pi + past_out + past_in) * k / count
            line.append(eye_outline(st, side, a if side > 0 else math.pi - a))
        bm = bmesh.new()
        rings = []
        for k in range(count + 1):
            t = k / count
            half = tip + (wide - tip) * math.sin(math.pi * t) ** 0.55
            x, z = line[k]
            length = math.hypot(x, z)
            in_by = 1.0 - (half - 0.0003) / length
            x, z = side * st.eye_x + x * in_by, st.eye_z + z * in_by
            p, n = surf(st, x, z)
            line[k] = (p, n, half)
        for k, (p, n, half) in enumerate(line):
            tangent = (line[min(k + 1, count)][0] - line[max(k - 1, 0)][0]).normalized()
            across = n.cross(tangent).normalized()
            rings.append(geo.ring(p, across, n, 10, half, 0.00125 * (0.55 + 0.45 * half / wide), 2.5))
        first = line[0][0] + (line[0][0] - line[1][0]).normalized() * tip
        last = line[-1][0] + (line[-1][0] - line[-2][0]).normalized() * tip
        geo.loft(bm, rings, start=first, end=last)
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R5_Lash_{tag}", bm, mats["lash"], place, subsurf=2))
    return out


def build_mouth(st: Style, mats, matrix: Matrix):
    place = matrix @ Matrix.Translation(st.centre)
    out = []
    # Upper teeth: one rounded band just inside the upper lip, following its curve.
    bm = bmesh.new()
    width = st.mouth_w * st.extra.get('teeth_w', 0.80)
    path, radii = [], []
    steps = 10
    for k in range(steps + 1):
        t = k / steps * 2.0 - 1.0
        x = width * t
        u = abs(x) / st.mouth_w
        top = st.mouth_corner * (1.0 + st.smirk * math.copysign(1.0, x) * u) * u**1.6
        # The upper edge is tucked behind the lip.
        z = st.mouth_z + top - 0.0042 + 0.0010 * (1.0 - t * t)
        p, n = surf(st, x, z)
        # Set back and thinned towards the ends, so no white corner looks out past the lips.
        path.append(p - n * (st.extra.get('teeth_in', 0.0062) + st.extra.get('teeth_back', 0.0) * t**4))
        thin = st.extra.get('teeth_thin', 0.3)
        taper = 1.0 - max(0.45, thin) * t**6
        radii.append((0.0028 * (1.0 - thin * t**6), 0.0056 * taper))
    geo.tube(bm, path, radii, n=10, ref=(0.0, 0.0, 1.0), power=3.0)
    out.append(geo.make_object("R4A_Teeth", bm, mats["teeth"], place, subsurf=2))
    # Tongue: the cap of a wide mound that rises out of the floor of the mouth, so it reads as
    # part of the mouth and not as a ball lying in it.
    bm = bmesh.new()
    zc = st.mouth_z - st.mouth_open * 0.84
    p, n = surf(st, 0.0, zc)
    centre = p - n * st.extra.get('tongue_in', 0.0200)
    rings = []
    lat = 9
    rx, ry, rz = st.mouth_w * 0.90 * st.tongue, 0.0150, st.mouth_open * 0.44 * st.tongue
    for j in range(1, lat):
        th = math.pi * j / lat
        ring = []
        for i in range(20):
            a = math.tau * i / 20
            # A shallow groove down the middle.
            groove = 1.0 - 0.05 * math.exp(-(math.cos(a) / 0.22) ** 2) * max(math.cos(th), 0.0)
            # Along the middle the top half stands further forward, so red shows between the lips in
            # profile; from the front the outline is the same.
            full = 0.5 * max(-math.sin(a), 0.0) ** 6 if st.mouth_wrap and th < math.pi / 2 else 0.0
            ring.append(centre + Vector((rx * math.sin(th) * math.cos(a),
                                         ry * math.sin(th) ** (1.0 - full) * math.sin(a),
                                         rz * math.cos(th) * groove)))
        rings.append(ring)
    tongue = mats["tongue"]
    if st.mouth_fill:
        _full_tongue(st, rings, centre, rx, rz)
        tongue = _deep_tongue(mats)
    geo.loft(bm, rings, start=centre + Vector((0, 0, rz * 0.95)), end=centre - Vector((0, 0, rz)))
    if st.mouth_fill:
        # The top of the tongue lies in the shade of the teeth.
        deep = bm.verts.layers.float.new("deep")
        for v in bm.verts:
            v[deep] = float(smooth(0.05, 0.92, (v.co.z - centre.z) / rz))
    out.append(geo.make_object("R4A_Tongue", bm, tongue, place, subsurf=2))
    if st.mouth_fill:
        out.append(_mouth_fill(st, mats, place))
    return out


def _deep_tongue(mats):
    """The tongue's material, going over into the dark red of the mouth where the "deep" weight says."""
    if "tongue_deep" in mats:
        return mats["tongue_deep"]
    material = mats["tongue"]
    if not material.name.startswith("R3_Clay"):
        material = material.copy()
        material.name = "R5_TongueDeep"
        tree = material.node_tree
        colour = tree.nodes["Principled BSDF"].inputs["Base Color"]
        weight = tree.nodes.new("ShaderNodeAttribute")
        weight.attribute_name = "deep"
        mix = tree.nodes.new("ShaderNodeMixRGB")
        # Standing nearer to the lips the tongue faces down more; a lighter base keeps its approved look.
        lift = tree.nodes.new("ShaderNodeMixRGB")
        lift.blend_type = "MULTIPLY"
        lift.inputs["Fac"].default_value = 1.0
        lift.inputs["Color1"].default_value = colour.default_value
        lift.inputs["Color2"].default_value = (1.17, 1.17, 1.17, 1.0)
        if colour.is_linked:
            tree.links.new(colour.links[0].from_socket, lift.inputs["Color1"])
        tree.links.new(lift.outputs["Color"], mix.inputs["Color1"])
        mix.inputs["Color2"].default_value = spec.hex_to_linear("#A82E27")
        tree.links.new(weight.outputs["Fac"], mix.inputs["Fac"])
        tree.links.new(mix.outputs["Color"], colour)
    mats["tongue_deep"] = material
    return material


def _full_tongue(st: Style, rings, centre: Vector, rx: float, rz: float) -> None:
    """Brings the front of the mound up behind the lips along the middle, so that in profile it fills
    the opening. Straight forward only: its outline from the front stays as it is."""
    near, soft, reach = st.mouth_fill[1:4]
    points = [p for ring in rings for p in ring if p.y < centre.y - 1e-6]
    x, z = (np.array([p[k] for p in points]) for k in (0, 2))
    lips = finished_y(st, x, z)
    rho = np.clip(((x - centre.x) / rx) ** 2 + ((z - centre.z) / rz) ** 2, 0.0, 1.0)
    # The recess grows towards the mound's edge, which keeps the edge round.
    goal = lips + near + soft * (1.0 - np.sqrt(1.0 - rho))
    weight = np.exp(-((x / reach) ** 2))
    old = np.array([p.y for p in points])
    new = old + np.minimum(goal - old, 0.0) * weight
    # Nowhere nearer than that to the lips, or it comes through the skin beside the lower lip.
    for p, y in zip(points, np.maximum(new, lips + near)):
        p.y = y


def _mouth_fill(st: Style, mats, place: Matrix):
    """The inside of the mouth, standing close behind the lips along the middle and falling back into
    the cavity at both sides. Without it one looks in at one corner in profile and out at the other,
    and the teeth and the tongue hang in the air."""
    recess, deep, reach = st.mouth_fill[0], st.mouth_fill[4], st.mouth_fill[5]
    mid = st.mouth_z + (st.mouth_corner - st.mouth_open) * 0.5
    around, steps = 48, 10
    flat = []
    for j in range(steps, 0, -1):
        for i in range(around):
            x, z = mouth_outline(st, math.tau * (i + 0.5) / around)
            k = j / steps * 1.01
            flat.append((x * k, mid + (st.mouth_z + z - mid) * k))
    flat.append((0.0, mid))
    x, z = np.array(flat).T
    y = finished_y(st, x, z) + recess + (deep - recess) * (1.0 - np.exp(-((x / reach) ** 2)))
    points = [Vector(p) for p in zip(x, y, z)]
    bm = bmesh.new()
    rows = [points[j * around:(j + 1) * around] for j in range(steps)]
    geo.loft(bm, rows, end=points[-1])
    dark = materials.variant(mats, "mouth_fill", "#541412", rough=0.55)
    return geo.make_object("R5_MouthFill", bm, dark, place, subsurf=1)


def build_brows(st: Style, mats, matrix: Matrix):
    place = matrix @ Matrix.Translation(st.centre)
    out = []
    for side in (1, -1):
        bm = bmesh.new()
        raise_ = st.extra.get('brow_raise', 0.0) if side > 0 else 0.0
        a = Vector((st.brow_in[0], 0.0, st.brow_in[1] + raise_ * 0.6))
        c = Vector((st.brow_out[0], 0.0, st.brow_out[1] + raise_))
        mid = a.lerp(c, 0.45) + Vector((0.0, 0.0, st.brow_arch))
        points = [a, *geo.bezier(a, mid, c, 15), c]
        path, radii = [], []
        count = len(points)
        for k, point in enumerate(points):
            t = k / (count - 1)
            p, n = surf(st, side * point.x, point.z, st.brow_lift)
            path.append(p)
            # Thickest a third of the way out, rounded at both ends, thinning to the temple.
            belly = 1.0 + 0.10 * math.exp(-((t - 0.30) / 0.22) ** 2)
            thick = st.brow_thick * belly * (1.0 - (1.0 - st.brow_taper) * t**1.4)
            blunt = st.brow_blunt
            ends = min(math.sin(math.pi * min(t / (0.36 * blunt), 0.5)) ** 0.5 if t < 0.5 else
                       math.sin(math.pi * min((1.0 - t) / (0.40 * blunt), 0.5)) ** 0.5, 1.0)
            ends = max(ends, 0.42) if 0 < k < count - 1 else 0.42
            # Flatter at the nose end, or it stands out of the forehead in profile.
            low = st.brow_flat + (1.0 - st.brow_flat) * float(smooth(0.0, 0.34, t))
            radii.append((thick * 0.5 * ends, st.brow_depth * (0.6 + 0.4 * ends) * low))
        rings = []
        for k, p in enumerate(path):
            tangent = (path[min(k + 1, count - 1)] - path[max(k - 1, 0)]).normalized()
            n = normal_at(st, p)
            across = n.cross(tangent).normalized()
            rings.append(geo.ring(p, across, n, 10, radii[k][0], radii[k][1], 2.6))
        geo.loft(bm, rings, start=path[0], end=path[-1])
        tag = "L" if side > 0 else "R"
        out.append(geo.make_object(f"R4A_Brow_{tag}", bm, mats["brow"], place, subsurf=2))
    return out
