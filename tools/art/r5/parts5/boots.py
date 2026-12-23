"""Boots, cream trouser cuffs and soles.

The boot is an implicit body (toe dome, heel, shaft melted together) sampled by rays from one inner
point, so leather panels, strap and stitches can be laid on exactly the same surface at a chosen
lift. All of it is rigid in the foot frame; only the cuff follows the shin.
Local coordinates here are the LEFT foot's: +x outwards, -y toe, h = height above the ground.
"""

from __future__ import annotations

import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from bust import geo, spec
from bust import mats as M
from bust.rig import Pose, frame_from, solve

G = spec.ANKLE_Z  # the foot frame's origin is this far above the ground
CORE = np.array([0.0, -0.012, 0.060])  # every point of the boot's skin is visible from here

SOLE_TOP = 0.0385
SOLE_HEEL, SOLE_TOE = 0.0785, -0.1480
GROOVE_Z = 0.0128  # roof of the tread grooves
GIVE, MOST = 0.55, math.radians(26.0)  # the cuff takes this share of the shin's tilt, and never more than the most
CUFF_LOW, CUFF_HIGH = -0.0241, 0.0131  # lower and upper edge of the cuff in its own frame
CUFF_X, CUFF_Y = 0.0605, 0.0680  # its outer half axes
RIM_W = 0.0235  # width of the outer ring of tread blocks


# --- the leather body --------------------------------------------------------------------------
def _blob(p, c, r, power):
    q = np.abs((p - np.array(c)) / np.array(r)) ** power
    return ((q.sum(-1)) ** (1.0 / power) - 1.0) * min(r)


def field(p: np.ndarray) -> np.ndarray:
    """Below 0 inside the boot."""
    p = np.asarray(p, float)
    # The toe cap is boxier from the side (2.9) than from the front (2.1): a bulb, not a ball.
    q = np.abs((p - np.array([-0.0015, -0.0670, 0.042])) / np.array([0.0620, 0.0670, 0.0545]))
    side = (q[..., 1] ** 2.9 + q[..., 2] ** 2.9) ** (1 / 2.9)
    toe = ((side**2.12 + q[..., 0] ** 2.12) ** (1 / 2.12) - 1.0) * 0.0545
    heel = _blob(p, (0.0, 0.0110, 0.044), (0.0525, 0.0550, 0.0590), 2.4)
    x, y, h = p[..., 0], p[..., 1] + 0.001, p[..., 2]
    # The ankle is a hair fuller half way up, which reads as padding; the top closes as a ball.
    pad = 1.0 + 0.035 * np.exp(-(((h - 0.112) / 0.016) ** 2))
    flat = np.sqrt((x / (0.0525 * pad)) ** 2 + (y / (0.0570 * pad)) ** 2 + 1e-12)
    dome = np.maximum(h - 0.140, 0.0) / 0.042
    shaft = (np.sqrt(flat**2 + dome**2) - 1.0) * 0.054
    k = 0.0070
    d = np.stack([toe, heel, shaft])
    low = d.min(0)
    return low - k * np.log(np.exp(-(d - low) / k).sum(0))


def hit(directions, origin=CORE) -> np.ndarray:
    d = np.asarray(directions, float)
    d = d / np.linalg.norm(d, axis=-1, keepdims=True)
    lo, hi = np.zeros(d.shape[:-1]), np.full(d.shape[:-1], 0.25)
    for _ in range(34):
        mid = (lo + hi) * 0.5
        inside = field(origin + d * mid[..., None]) < 0
        lo, hi = np.where(inside, mid, lo), np.where(inside, hi, mid)
    return origin + d * lo[..., None]


def snap(p) -> np.ndarray:
    return hit(np.asarray(p, float) - CORE)


def normal(p) -> np.ndarray:
    p, e = np.asarray(p, float), 4e-4
    g = np.stack([field(p + np.eye(3)[i] * e) - field(p - np.eye(3)[i] * e) for i in range(3)], -1)
    return g / np.linalg.norm(g, axis=-1, keepdims=True)


def flank(y: float, h: float, sign: int) -> np.ndarray:
    """The skin point at this y and height on the outer (+1) or inner side."""
    return hit(np.array([float(sign), 0.0, 0.0]), np.array([0.0, y, h]))


def spline(points, n: int) -> np.ndarray:
    """Catmull-Rom through the points, resampled to n even steps."""
    p = np.asarray(points, float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        t = np.linspace(0, 1, 40, endpoint=False)[:, None]
        a, b, c, d = p[i - 1], p[i], p[i + 1], p[i + 2]
        out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2
                          + (3 * b - a - 3 * c + d) * t**3))
    return resample(np.vstack([*out, p[-2:-1]]), n)


def resample(p: np.ndarray, n: int) -> np.ndarray:
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    at = np.linspace(0, s[-1], n)
    return np.stack([np.interp(at, s, p[:, i]) for i in range(p.shape[1])], -1)


# --- mesh plumbing -----------------------------------------------------------------------------
def grid_mesh(name, pts, materials, matrix, side, wrap=False, outward=None, subsurf=0, face_mat=None):
    """pts[j][i] in left-foot coordinates. outward: a direction field that the faces must follow."""
    rows, cols = pts.shape[:2]
    v = pts.reshape(-1, 3).copy()
    faces, index = [], []
    for j in range(rows - 1):
        for i in range(cols if wrap else cols - 1):
            k = (i + 1) % cols
            faces.append((j * cols + i, j * cols + k, (j + 1) * cols + k, (j + 1) * cols + i))
            index.append(face_mat(j, i) if face_mat else 0)
    f = np.array(faces)
    nrm = np.cross(v[f[:, 2]] - v[f[:, 0]], v[f[:, 3]] - v[f[:, 1]])
    ref = outward.reshape(-1, 3)[f[:, 0]] if outward is not None else v[f[:, 0]] - v.mean(0)
    flip = (nrm * ref).sum() < 0
    if (side < 0) != flip:
        f = f[:, ::-1]
    v[:, 0] *= side
    v[:, 2] -= G
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(v.tolist(), [], f.tolist())
    for m in materials if isinstance(materials, (list, tuple)) else [materials]:
        mesh.materials.append(m)
    mesh.polygons.foreach_set("material_index", index)
    mesh.shade_smooth()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = matrix
    if subsurf:
        mod = obj.modifiers.new("Subdivision", "SUBSURF")
        mod.levels = mod.render_levels = subsurf
    return obj


def stitches(name, line, mats, matrix, side, dash=0.0036, gap=0.0024, width=0.00080, lift=0.0002):
    import bmesh

    bm = bmesh.new()
    flip = np.array([side, 1.0, 1.0])
    down = np.array([0.0, 0.0, G])
    n = normal(line[0]) if len(line) == 2 and np.ndim(line[0]) == 2 else None
    pts, nrm = line if n is not None else (line, normal(line))
    geo.dashes(bm, [Vector(p * flip - down) for p in pts], [Vector(q * flip) for q in nrm], dash=dash,
               gap=gap, width=width, lift=lift)
    return geo.make_object(name, bm, mats["boot_thread"], matrix, subsurf=1)


# --- parts of the boot -------------------------------------------------------------------------
def body(mats, matrix, side, tag):
    cols, rows = 144, 72
    # Columns crowd at the back, where the shaft seam is a groove.
    a = np.linspace(-math.pi, math.pi, cols, endpoint=False)
    a = a + 0.55 * np.sin(a)
    e = np.radians(np.linspace(-42.0, 89.5, rows))
    aa, ee = np.meshgrid(a, e)
    d = np.stack([np.sin(aa) * np.cos(ee), -np.cos(aa) * np.cos(ee), np.sin(ee)], -1)
    p = hit(d)
    n = normal(p)
    behind = np.clip(p[..., 1] / 0.02, 0, 1)
    seam = np.exp(-((p[..., 0] / 0.0011) ** 2)) * behind
    lips = np.exp(-(((np.abs(p[..., 0]) - 0.0030) / 0.0018) ** 2)) * behind
    p = p + n * (-0.0012 * seam + 0.0005 * lips)[..., None]
    p[..., 2] = np.maximum(p[..., 2], 0.030)
    return grid_mesh(f"R5_Boot_{tag}", p, mats["boot_navy"], matrix, side, wrap=True, outward=n)


def panel(name, edge, foot, mats, matrix, side, thick=0.0023, roll=0.0026, seam=0.0062):
    """A leather panel between its visible edge and a hidden line under the welt, plus its stitches."""
    near = np.array([0, 0.0003, 0.0008, 0.0015, 0.0026, 0.0036, 0.0046, 0.0054, 0.0062, 0.0070, 0.0080, 0.0100])
    span = np.linalg.norm(foot - edge, axis=-1)
    rows = []
    for d in near:
        rows.append(np.minimum(d, span * d / 0.022) / np.maximum(span, 1e-6))
    last = rows[-1]
    rows += [last + (1.0 - last) * t for t in np.linspace(0, 1, 34)[1:]]
    t = np.stack(rows)[..., None]
    p = snap(edge[None] * (1 - t) + foot[None] * t)
    n = normal(p)
    dist = np.linalg.norm(p - p[:1], axis=-1)
    rise = np.sqrt(np.clip(1 - (1 - np.clip(dist / roll, 0, 1)) ** 2, 0, 1))
    lift = -0.0006 + (thick + 0.0006) * rise - 0.0007 * np.exp(-(((dist - seam) / 0.0010) ** 2))
    lift += 0.0005 * np.exp(-(((dist - 0.0030) / 0.0016) ** 2))
    skin = p + n * lift[..., None]
    skin[..., 2] = np.maximum(skin[..., 2], 0.026)
    made = [grid_mesh(name, skin, mats["boot_navy"], matrix, side, outward=n)]
    # The stitch line runs in the panel's own shallow groove.
    line, nrm = [], []
    for i in range(p.shape[1]):
        j = np.argmin(np.abs(dist[:, i] - seam))
        if dist[-1, i] > seam and p[j, i, 2] > SOLE_TOP + 0.002:
            line.append(skin[j, i])
            nrm.append(n[j, i])
    made.append(stitches(name + "Stitch", (np.array(line), np.array(nrm)), mats, matrix, side))
    return made


def vamp(mats, matrix, side, tag):
    sides = [(-0.026, 0.024), (-0.0275, 0.046), (-0.034, 0.066), (-0.0475, 0.0845)]
    left = [flank(y, h, 1) for y, h in sides]
    right = [flank(y, h, -1) for y, h in sides[::-1]]
    top = [snap((0.034, -0.0640, 0.0985)), snap((0.0, -0.0705, 0.1040)), snap((-0.034, -0.0640, 0.0985))]
    edge = snap(spline([*left, *top, *right], 120))
    a = np.linspace(0, 1, 120)
    start, end = edge[0], edge[-1]
    o = np.array([0.0, -0.026, 0.024])
    t0 = math.atan2(start[0], -(start[1] - o[1]) + 1e-9)
    t1 = math.atan2(end[0], -(end[1] - o[1]) + 1e-9)
    ang = t0 + (t1 - t0) * a
    foot = hit(np.stack([np.sin(ang), -np.cos(ang), np.zeros_like(ang)], -1), o)
    return panel(f"R5_BootVamp_{tag}", edge, foot, mats, matrix, side)


def counter(mats, matrix, side, tag):
    sides = [(-0.0015, 0.024), (0.0015, 0.046), (0.0100, 0.0695), (0.0270, 0.0875), (0.0440, 0.0945)]
    left = [flank(y, h, 1) for y, h in sides]
    right = [flank(y, h, -1) for y, h in sides[::-1]]
    edge = snap(spline([*left, snap((0.0, 0.066, 0.0975)), *right], 110))
    o = np.array([0.0, -0.0015, 0.024])
    ang = np.linspace(math.pi / 2, -math.pi / 2, 110)
    foot = hit(np.stack([np.sin(ang), np.cos(ang), np.zeros_like(ang)], -1), o)
    return panel(f"R5_BootCounter_{tag}", edge, foot, mats, matrix, side, thick=0.0026)


def strap(mats, matrix, side, tag):
    half, thick, roll = 0.0182, 0.0060, 0.0048
    ends = [(-0.0165, 0.1050), (-0.0270, 0.1060), (-0.0400, 0.1085)]
    left = [flank(y, h, 1) for y, h in ends]
    right = [flank(y, h, -1) for y, h in ends[::-1]]
    middle = [snap((0.026, -0.0560, 0.1140)), snap((0.0, -0.0640, 0.1175)), snap((-0.026, -0.0560, 0.1140))]
    line = snap(spline([*left, *middle, *right], 400))
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    total = s[-1]
    r = 0.0172  # corner radius of the tab, so the end is round but not a full circle
    q = np.linspace(0, 1, 15) ** 1.8 * r
    at = np.concatenate([q, np.linspace(r, total - r, 72)[1:-1], total - q[::-1]])
    c = np.stack([np.interp(at, s, line[:, i]) for i in range(3)], -1)
    tangent = np.gradient(c, at, axis=0)
    n = normal(c)
    across = np.cross(n, tangent)
    across /= np.linalg.norm(across, axis=-1, keepdims=True)
    inset = np.maximum(r - np.minimum(at, total - at), 0)
    width = half - r + np.sqrt(np.maximum(r * r - inset**2, 0)) + 1e-5
    u = np.sin(np.linspace(-1, 1, 33) * math.pi / 2)
    w = u[:, None] * width[None]
    p = snap(c[None] + across[None] * w[..., None])
    nn = normal(p)
    # Distance to the outline of the rounded tab.
    dx = np.minimum(at, total - at)[None] - r
    dy = np.abs(w) - (half - r)
    dist = np.where((dx < 0) & (dy > 0), r - np.hypot(np.minimum(dx, 0), np.maximum(dy, 0)),
                    np.minimum(dx + r, half - np.abs(w)))
    rise = np.sqrt(np.clip(1 - (1 - np.clip(dist / roll, 0, 1)) ** 2, 0, 1))
    lift = -0.0008 + (thick + 0.0008) * rise
    made = [grid_mesh(f"R5_BootStrap_{tag}", p + nn * lift[..., None], mats["boot_navy"], matrix, side, outward=nn)]

    import bmesh

    bm = bmesh.new()
    front = len(line) // 2
    for half_line in (slice(0, front), slice(front, None)):
        i = half_line.start + int(np.argmin(np.abs(line[half_line, 1] + 0.0415)))
        o, axis = line[i], normal(line[i])
        o = o + axis * (thick - 0.0004)
        profile = [(0.0, 0.0044), (0.0028, 0.0041), (0.0054, 0.0031), (0.0072, 0.0015), (0.0079, 0.0002),
                   (0.0078, -0.0012)]
        geo.lathe(bm, profile, (o[0] * side, o[1], o[2] - G), (axis[0] * side, axis[1], axis[2]), n=20)
    made.append(geo.make_object(f"R5_BootRivets_{tag}", bm, mats["gold"], matrix))
    return made


# --- the sole ----------------------------------------------------------------------------------
def outline(n: int = 720) -> np.ndarray:
    """The sole's edge seen from above, from the toe tip round the outer side, evenly spaced."""
    a = np.linspace(0, math.tau, 2881)
    cy, ry = (SOLE_HEEL + SOLE_TOE) / 2, (SOLE_HEEL - SOLE_TOE) / 2
    e = 2 / 2.45
    y = cy - ry * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** e
    t = np.clip((SOLE_HEEL - y) / (2 * ry), 0, 1)
    t = t * t * (3 - 2 * t)
    x = np.sign(np.sin(a)) * np.abs(np.sin(a)) ** e * (0.0660 + 0.0065 * t) - 0.0015 * t
    return resample(np.stack([x, y], -1), n + 1)[:-1]


def slot_mask(line: np.ndarray, s: np.ndarray, total: float):
    """(centre arc length, half width) of each notch along the outline."""
    out = []
    y, x = line[:, 1], line[:, 0]
    toe, heel = y < -0.09, y > 0.03

    def nearest(cost):
        return s[int(np.argmin(cost))]

    for sign in (1, -1):
        flankside = np.where(x * sign > 0, 0, 1)
        out.append((nearest(np.abs(x - sign * 0.0400) + ~toe), 0.0030))
        for yy in (-0.0660, -0.1040, 0.0480):
            out.append((nearest(np.abs(y - yy) + flankside), 0.0030))
        out.append((nearest(np.abs(x - sign * 0.0215) + ~heel), 0.0030))
        out.append((nearest(np.abs(y + 0.0125) + flankside), 0.0165))
    out.append((nearest(np.abs(x) + ~toe), 0.0030))
    return out


def sole(mats, matrix, side, tag):
    line = outline()
    n = len(line)
    seg = np.linalg.norm(np.roll(line, -1, 0) - line, axis=1)
    s, total = np.concatenate([[0], np.cumsum(seg)[:-1]]), seg.sum()
    slots = slot_mask(line, s, total)
    soft = 0.0008
    at = list(np.linspace(0, total, 170, endpoint=False))
    for c, h in slots:
        at = [q for q in at if abs((q - c + total / 2) % total - total / 2) > h + 0.0030]
        steps = [-0.0028, -0.0016, -0.0008, -0.0004, 0.0, 0.0004, 0.0008]
        cols = [-h + q for q in steps] + ([] if h < 0.005 else list(np.linspace(-h + 0.004, h - 0.004, 9)))
        at += [(c + q) % total for q in cols + ([0.0] if h < 0.005 else []) + [-q for q in cols[:7][::-1]]]
    at = np.array(sorted(set(np.round(at, 7))))
    closed = np.vstack([line, line[:1]])
    ss = np.concatenate([s, [total]])
    o = np.stack([np.interp(at, ss, closed[:, i]) for i in range(2)], -1)
    ahead = np.stack([np.interp((at + 0.002) % total, ss, closed[:, i]) for i in range(2)], -1)
    behind = np.stack([np.interp((at - 0.002) % total, ss, closed[:, i]) for i in range(2)], -1)
    tan = ahead - behind
    tan /= np.linalg.norm(tan, axis=1, keepdims=True)
    inward = np.stack([-tan[:, 1], tan[:, 0]], -1)
    if ((np.array([0, -0.03]) - o) * inward).sum() < 0:
        inward = -inward
    raised, arch = np.zeros(len(at)), np.zeros(len(at))
    for c, h in slots:
        d = np.abs((at - c + total / 2) % total - total / 2) - h  # below 0 inside the notch
        q = np.clip((soft - d) / (2 * soft), 0, 1)
        raised = np.maximum(raised, q * q * (3 - 2 * q))
        if h > 0.005:
            arch = np.maximum(arch, q * q * (3 - 2 * q))
    T, W, Z = SOLE_TOP, RIM_W, GROOVE_Z
    # (inset, height): over the welt, down the wall, under the lugs, up into the ring groove.
    prof = [(0.022, T - 0.001), (0.0085, T), (0.0060, T - 0.0001), (0.0040, T - 0.0006), (0.0022, T - 0.0017),
            (0.0009, T - 0.0034), (0.0002, T - 0.0056), (-0.0002, T - 0.009), (-0.0003, 0.022), (-0.0001, 0.0165),
            (0.0, 0.0140), (0.0, 0.0114), (0.0, 0.0070), (0.0002, 0.0045), (0.0008, 0.0026), (0.0019, 0.0011),
            (0.0034, 0.0003), (0.0055, 0.0), (0.0120, 0.0), (W - 0.0042, 0.0), (W - 0.0024, 0.0004),
            (W - 0.0011, 0.0015), (W - 0.0003, 0.0034), (W, 0.0060), (W + 0.0003, 0.0095), (W + 0.0014, Z),
            (W + 0.0060, Z)]
    rows = []
    # The wide notch under the arch is a niche: 8 mm in, the sole comes down again and closes it.
    back = 16
    for j, (inset, z) in enumerate(prof):
        if back <= j < back + 4:
            deep, low = ((0.0066, Z), (0.0080, Z), (0.0084, 0.0100), (0.0088, 0.0004))[j - back]
        else:
            deep, low = inset, z if j > back else Z
        q = o + inward * (inset + (deep - inset) * arch)[:, None]
        zz = np.where(z < Z, z + (Z - z) * raised * (1.0 - arch) + (low - z) * arch, z)
        rows.append(np.column_stack([q, zz]))
    q = rows[-1].copy()
    q[:, 0], q[:, 1] = 0.0, np.clip(q[:, 1], -0.100, 0.030)
    rows.append(q)
    under = 24
    cut = (raised > 0.6) & (np.roll(raised, -1) > 0.6)
    made = [grid_mesh(f"R5_Sole_{tag}", np.stack(rows), [mats["sole_cream"], mats["sole_groove"]], matrix, side,
                      wrap=True, face_mat=lambda j, i: 1 if j >= under or (j >= 11 and cut[i] and not (j >= back + 1 and arch[i] > 0.6)) else 0)]
    made += tread(o + inward * (W + 0.0030), mats, matrix, side, tag)
    return made


def tread(edge, mats, matrix, side, tag):
    """The blocks inside the ring: two under the heel, three under the ball."""
    made = []
    top, bottom = edge[:, 1].max(), edge[:, 1].min()
    cuts = [(0.0320, top), (0.0065, 0.0290), (-0.0645, -0.0320), (-0.1000, -0.0675), (bottom, -0.1030)]
    outer, inner = edge[edge[:, 0] >= 0], edge[edge[:, 0] < 0]
    outer, inner = outer[np.argsort(outer[:, 1])], inner[np.argsort(inner[:, 1])]
    for k, (lo, hi) in enumerate(cuts):
        w = np.sin(np.linspace(-1, 1, 25) * math.pi / 2)
        ys = lo + (hi - lo) * (w + 1) / 2
        right = np.interp(ys, outer[:, 1], outer[:, 0])
        left = np.interp(ys, inner[:, 1], inner[:, 0])
        fine = np.linspace(lo, hi, 160)
        poly = np.vstack([np.column_stack([np.interp(fine, outer[:, 1], outer[:, 0]), fine]),
                          np.column_stack([np.interp(fine, inner[:, 1], inner[:, 0]), fine])[::-1]])
        a, b = poly, np.roll(poly, -1, 0)
        x = left[:, None] + (right - left)[:, None] * (np.sin(np.linspace(-1, 1, 33) * math.pi / 2) + 1)[None] / 2
        p = np.stack([x, np.repeat(ys[:, None], 33, 1)], -1)
        ab = b - a
        t = np.clip(((p[..., None, :] - a) * ab).sum(-1) / np.maximum((ab**2).sum(-1), 1e-14), 0, 1)
        dist = np.linalg.norm(p[..., None, :] - (a + t[..., None] * ab), axis=-1).min(-1)
        rise = np.sqrt(np.clip(1 - (1 - np.clip(dist / 0.0030, 0, 1)) ** 2, 0, 1))
        z = (GROOVE_Z + 0.001) * (1 - rise)
        pts = np.concatenate([p, z[..., None]], -1)
        down = np.broadcast_to(np.array([0.0, 0.0, -1.0]), pts.shape)
        made.append(grid_mesh(f"R5_Tread{k}_{tag}", pts, mats["sole_cream"], matrix, side, outward=down))
    return made


# --- the trouser cuff --------------------------------------------------------------------------
def _tilt(rig, side) -> Vector:
    """How far the cuff leans on the boot, as axis times angle in the foot's frame; 0 in the rest pose."""
    lean = []
    for legs in (solve(Pose()).legs[side], rig.legs[side]):
        lean.append((legs[3].to_3x3().inverted() @ (legs[1] - legs[2])).normalized())
    turn = lean[0].rotation_difference(lean[1])
    # Shared out between shaft and trousers: a cuff that followed the shin alone would saw into the shaft.
    return turn.axis * (MOST * math.tanh(GIVE * turn.angle / MOST)) if turn.angle > 1e-6 else Vector()


def cuff_frame(rig, side) -> Matrix:
    """Level on the boot in the rest pose; elsewhere it leans part of the way after the shin."""
    foot = rig.legs[side][3]
    tilt = _tilt(rig, side)
    up = Quaternion(tilt.normalized(), tilt.length) @ Vector((0.0, 0.0, 1.0)) if tilt.length > 1e-6 else Vector((0.0, 0.0, 1.0))
    return frame_from(rig.legs[side][2], foot.to_3x3() @ up, foot.col[0].to_3d())


def _soft_min(x, most, width):
    return 0.5 * (x + most - np.sqrt((x - most) ** 2 + width**2))


def _turned(p, axis, angle):
    c, s = np.cos(angle)[:, None], np.sin(angle)[:, None]
    return p * c + np.cross(np.broadcast_to(axis, p.shape), p) * s + axis * (p @ axis)[:, None] * (1 - c)


def follow(p, rig, side, rigid=False) -> np.ndarray:
    """The shaft bends with the cuff and ends inside it. p: points in the foot's frame; rigid keeps their shape."""
    tilt = np.array(_tilt(rig, side))
    angle = float(np.linalg.norm(tilt))
    axis = tilt / angle if angle > 1e-6 else np.array([1.0, 0.0, 0.0])
    at = np.broadcast_to(p.mean(0), p.shape) if rigid else p
    # The toe cap, which reaches higher than the heel, stays as it is.
    start = 0.080 + 0.017 * np.clip((-at[:, 1] - 0.015) / 0.035, 0.0, 1.0)
    share = np.clip((at[:, 2] + G - start) / (0.138 - start), 0.0, 1.0)
    share = share * share * (3 - 2 * share)
    p = _turned(p, axis, angle * share)
    if rigid:
        return p
    into = np.array((rig.legs[side][3].inverted() @ cuff_frame(rig, side)).to_3x3())
    q = p @ into
    r = np.hypot(q[:, 0] / CUFF_X, (q[:, 1] + 0.001) / CUFF_Y)
    # Inside the cuff no leather may come near its outer wall; right under it the shaft swells out again.
    room = 0.885 + np.maximum(CUFF_LOW + 0.0020 - q[:, 2], 0.0) / 0.012 * (1.0 - 0.85 * min(angle / 0.35, 1.0))
    pull = np.minimum((_soft_min(r, room, 0.03) + 0.004) / np.maximum(r, 1e-6), 1.0)
    pull = 1.0 - (1.0 - pull) * np.clip(share / 0.35, 0.0, 1.0)
    q[:, 0] *= pull
    q[:, 1] = (q[:, 1] + 0.001) * pull - 0.001
    q[:, 2] = _soft_min(q[:, 2], CUFF_HIGH - 0.0105, 0.004)
    return q @ into.T


def cuff(rig, mats, side, tag):
    cols = 160
    a = np.linspace(0, math.tau, cols, endpoint=False)
    sec = []
    m = 28
    for i in range(m):  # rounded box section, (radial, vertical)
        b = math.tau * i / m
        c, q = math.cos(b), math.sin(b)
        sec.append((math.copysign(abs(c) ** (2 / 3.6), c), math.copysign(abs(q) ** (2 / 2.9), q)))
    uneven = 1 + 0.009 * np.sin(2 * a + 0.7) + 0.005 * np.sin(3 * a + 2.1) + 0.0015 * np.sin(5 * a)
    sag = 0.0008 * np.sin(2 * a + 1.9) + 0.0004 * np.sin(3 * a)
    tall = 0.0186 * (1 + 0.02 * np.sin(2 * a + 0.4) + 0.008 * np.sin(4 * a + 1.0))
    crease = np.exp(-(((a - math.radians(205.0)) / 0.028) ** 2))
    rows = []
    for u, v in [*sec, sec[0]]:
        r = 0.0125 * (u - 1.0)
        grow = 0.0012 * (1 - v * v) - 0.0013 * crease * max(u, 0.0)
        x = (0.0605 * uneven + r + grow) * np.cos(a)
        y = (0.0680 * uneven + r + grow) * np.sin(a)
        rows.append(np.column_stack([x, y - 0.001, v * tall + sag - 0.0055 + G]))
    pts = np.stack(rows)
    centre = np.array([0.0, 0.0, G - 0.0055])
    radial = pts - centre
    radial[..., 2] = 0
    outward = radial * np.array([u for u, _ in [*sec, sec[0]]])[:, None, None]
    return grid_mesh(f"R5_TrouserCuff_{tag}", pts, mats["cuff_cream"], cuff_frame(rig, side), side, wrap=True,
                     outward=outward, subsurf=1)


def plug(rig, mats, side, tag):
    """A cushion of trouser cloth that closes the cuff, so that nothing in the boot can ever show through it."""
    a = np.linspace(0, math.tau, 48, endpoint=False)
    rows = []
    for t in (0.02, 0.2, 0.4, 0.6, 0.76, 0.86):
        z = CUFF_HIGH - 0.0045 - 0.0030 * (t / 0.86) ** 2
        rows.append(np.column_stack([CUFF_X * t * np.cos(a), CUFF_Y * t * np.sin(a) - 0.001, np.full(48, z + G)]))
    pts = np.stack(rows)
    return grid_mesh(f"R5_CuffPlug_{tag}", pts, mats["uniform"], cuff_frame(rig, side), side, wrap=True,
                     outward=np.broadcast_to(np.array([0.0, 0.0, 1.0]), pts.shape))


def _bend(obj, rig, side) -> None:
    mesh = obj.data
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    if "Rivets" in obj.name:  # two studs, one after the other
        half = len(co) // 2
        co = np.vstack([follow(co[:half], rig, side, True), follow(co[half:], rig, side, True)])
    else:
        co = follow(co, rig, side)
    mesh.vertices.foreach_set("co", co.ravel())
    mesh.update()


def build(mats, rig) -> list:
    leather = M.variant(mats, "boot_navy", "#18215A", rough=0.46, coat=0.16, kind="paint", level=0.35)
    if leather.name.startswith("R5_"):  # a broad soft gleam, as on polished vinyl
        leather.node_tree.nodes["Principled BSDF"].inputs["Coat Roughness"].default_value = 0.30
    M.variant(mats, "boot_thread", "#0E1230", rough=0.7)
    M.variant(mats, "sole_cream", "#E8D1B7", rough=0.72, kind="grain")
    M.variant(mats, "sole_groove", "#CBAB8A", rough=0.85)
    M.variant(mats, "cuff_cream", "#EDD6BD", rough=0.68, sheen=0.3, kind="grain")
    out = []
    for side in (1, -1):
        tag = "L" if side > 0 else "R"
        matrix = rig.legs[side][3]
        out += [cuff(rig, mats, side, tag), plug(rig, mats, side, tag), *sole(mats, matrix, side, tag)]
        for part in (body, vamp, counter, strap):
            made = part(mats, matrix, side, tag)
            made = made if isinstance(made, list) else [made]
            for obj in made:
                _bend(obj, rig, side)
            out += made
    return out
