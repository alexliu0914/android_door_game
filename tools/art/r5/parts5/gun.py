"""The toy blaster of ref/turn_gun.jpg, sculpted as signed distance fields and meshed to quads.

Local axes: the barrel points along -Y, +Z is up, the origin is on the bore line above the grip.
The outline is written in pixels of ref/turn_gun.jpg (see px()), so it can be compared with it directly.
The small SDF kit at the top (smin, smax, mesh) is also used by hands.py.
"""

from __future__ import annotations

import functools
import hashlib
from pathlib import Path

import bpy
import numpy as np

from bust import mats as M

K = 0.0004  # metres per reference pixel: the gun is 0.302 m long
ORIGIN = (230.0, 212.0)


# --- SDF kit ---------------------------------------------------------------------------------
def smin(a, b, k: float):
    """Union with a fillet about k wide."""
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k: float):
    return -smin(-a, -b, k)


def rbox(d, half, r: float):
    """Rounded box from a list of coordinate arrays relative to its centre."""
    q = [np.abs(c) - (h - r) for c, h in zip(d, half)]
    out = sum(np.maximum(c, 0.0) ** 2 for c in q)
    return np.sqrt(out) + np.minimum(functools.reduce(np.maximum, q), 0.0) - r


def extrude(d2, w, half: float, r: float):
    """A 2D field given a thickness of 2*half with rounded edges of radius r."""
    a, b = d2 + r, np.abs(w) - half + r
    return np.sqrt(np.maximum(a, 0.0) ** 2 + np.maximum(b, 0.0) ** 2) + np.minimum(np.maximum(a, b), 0.0) - r


def polygon(u, v, pts, r: float = 0.0):
    """Exact 2D polygon distance; r rounds the corners without growing the outline much."""
    pts = np.asarray(pts, dtype=float)
    if r:
        pts = _inset(pts, r)
    best = np.full(u.shape, 1e9)
    inside = np.zeros(u.shape, dtype=bool)
    for (ax, ay), (bx, by) in zip(pts, np.roll(pts, -1, axis=0)):
        ex, ey = bx - ax, by - ay
        wx, wy = u - ax, v - ay
        t = np.clip((wx * ex + wy * ey) / (ex * ex + ey * ey), 0.0, 1.0)
        best = np.minimum(best, (wx - ex * t) ** 2 + (wy - ey * t) ** 2)
        with np.errstate(divide="ignore", invalid="ignore"):
            cross = ((ay > v) != (by > v)) & (u < (bx - ax) * (v - ay) / (by - ay) + ax)
        inside ^= cross
    return np.where(inside, -1.0, 1.0) * np.sqrt(best) - r


def _inset(pts, r: float):
    """Moves every edge of the polygon inwards by r."""
    area = 0.5 * np.sum(pts[:, 0] * np.roll(pts[:, 1], -1) - np.roll(pts[:, 0], -1) * pts[:, 1])
    sign = 1.0 if area > 0 else -1.0
    out = []
    n = len(pts)
    for i in range(n):
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        e1, e2 = (b - a) / np.linalg.norm(b - a), (c - b) / np.linalg.norm(c - b)
        n1, n2 = sign * np.array([-e1[1], e1[0]]), sign * np.array([-e2[1], e2[0]])
        out.append(b + (n1 + n2) * r / (1.0 + n1 @ n2))
    return np.array(out)


def mesh(f, lo, hi, h: float):
    """Surface nets on a sparse grid, then every vertex is moved exactly onto f = 0."""
    lo = np.asarray(lo, dtype=float)
    block = 8
    cells = (np.ceil((np.asarray(hi) - lo) / h / block).astype(int)) * block
    coarse = [lo[i] + (np.arange(cells[i] // block) + 0.5) * block * h for i in range(3)]
    centre = np.stack(np.meshgrid(*coarse, indexing="ij"), -1).reshape(-1, 3)
    near = f(centre).reshape(cells // block)
    field = near
    for axis in range(3):
        field = np.repeat(field, block, axis=axis)
        field = np.concatenate([field, np.take(field, [-1], axis=axis)], axis=axis)
    limit = block * h * 0.87 * 1.7 + h
    active = np.abs(field) < limit
    # A grid point shared by two blocks counts as active if either is.
    for axis in range(3):
        shifted = np.zeros_like(active)
        index = [slice(None)] * 3
        source = [slice(None)] * 3
        index[axis], source[axis] = slice(1, None), slice(None, -1)
        shifted[tuple(index)] = active[tuple(source)]
        active |= shifted
    at = np.argwhere(active)
    values = np.empty(len(at))
    for start in range(0, len(at), 400000):
        values[start:start + 400000] = f(lo + at[start:start + 400000] * h)
    field[active] = values
    inside = field < 0.0
    count = np.zeros(cells, dtype=np.int8)
    total = np.zeros((*cells, 3), dtype=np.float32)
    shape = cells + 1
    crossings = []
    for axis in range(3):
        a = [slice(None)] * 3
        b = [slice(None)] * 3
        a[axis], b[axis] = slice(None, -1), slice(1, None)
        cut = np.argwhere(inside[tuple(a)] != inside[tuple(b)])
        step = np.eye(3, dtype=int)[axis]
        fa = field[tuple(cut.T)]
        fb = field[tuple((cut + step).T)]
        point = cut + step * (fa / (fa - fb))[:, None]
        crossings.append((axis, cut, fa < 0.0))
        o1, o2 = np.eye(3, dtype=int)[(axis + 1) % 3], np.eye(3, dtype=int)[(axis + 2) % 3]
        for du in (0, 1):
            for dv in (0, 1):
                cell = cut - du * o1 - dv * o2
                np.add.at(count, tuple(cell.T), 1)
                np.add.at(total, tuple(cell.T), point)
    used = np.argwhere(count > 0)
    ids = np.full(cells, -1)
    ids[tuple(used.T)] = np.arange(len(used))
    verts = total[tuple(used.T)] / count[tuple(used.T)][:, None]
    verts = lo + verts.astype(float) * h
    faces = []
    for axis, cut, out in crossings:
        o1, o2 = np.eye(3, dtype=int)[(axis + 1) % 3], np.eye(3, dtype=int)[(axis + 2) % 3]
        quad = np.stack([ids[tuple((cut - o1 - o2).T)], ids[tuple((cut - o2).T)], ids[tuple(cut.T)],
                         ids[tuple((cut - o1).T)]], axis=1)
        quad[~out] = quad[~out][:, ::-1]
        faces.append(quad)
    faces = np.concatenate(faces)
    for _ in range(3):
        verts = _relax(verts, faces, 0.5)
        verts = project(f, verts, h)
    return project(f, verts, h), faces


def cached(tag: str, source: str, make):
    """Keeps a sculpted mesh on disk, keyed by the module's own source, so a pose builds quickly."""
    key = hashlib.sha1(Path(source).read_bytes()).hexdigest()[:12]
    folder = Path(M.__file__).resolve().parents[1] / "out" / "hands" / "cache"
    path = folder / f"{tag}_{key}.npz"
    try:
        with np.load(path) as data:
            return data["verts"], data["faces"]
    except (OSError, ValueError, KeyError, EOFError):
        pass
    verts, faces = make()
    try:
        import os

        folder.mkdir(parents=True, exist_ok=True)
        temporary = folder / f"{tag}_{key}_{os.getpid()}.tmp.npz"
        np.savez(temporary, verts=verts, faces=faces)
        temporary.replace(path)
    except OSError:
        pass
    return verts, faces


def soften(pts, rounds: int = 2):
    """Chaikin corner cutting: turns a polygon into a smooth outline."""
    pts = np.asarray(pts, dtype=float)
    for _ in range(rounds):
        nxt = np.roll(pts, -1, axis=0)
        pts = np.stack([pts * 0.75 + nxt * 0.25, pts * 0.25 + nxt * 0.75], axis=1).reshape(-1, 2)
    return pts


def project(f, verts, h: float):
    eps = h * 0.25
    value = f(verts)
    grad = np.stack([(f(verts + e) - f(verts - e)) / (2 * eps) for e in np.eye(3) * eps], -1)
    size = np.maximum((grad * grad).sum(-1), 0.2)
    step = grad * (value / size)[:, None]
    length = np.maximum(np.linalg.norm(step, axis=1), 1e-12)
    return verts - step * np.minimum(1.0, h * 0.8 / length)[:, None]


def _relax(verts, faces, amount: float):
    total = np.zeros_like(verts)
    count = np.zeros(len(verts))
    for i in range(4):
        for j in (1, 3):
            np.add.at(total, faces[:, i], verts[faces[:, (i + j) % 4]])
            np.add.at(count, faces[:, i], 1)
    return verts + (total / count[:, None] - verts) * amount


def to_object(name: str, verts, faces, material, matrix=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts.tolist(), [], faces.tolist())
    data.materials.append(material)
    data.shade_smooth()
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    if matrix is not None:
        obj.matrix_world = matrix
    return obj


# --- the blaster -----------------------------------------------------------------------------
def px(*pairs):
    """Reference pixels to (y, z)."""
    return [((ORIGIN[0] - a) * K, (ORIGIN[1] - b) * K) for a, b in pairs]


def _bar(p, x0, x1, top, bottom, half, r, squash: float = 1.0):
    """A rounded bar covering a pixel rectangle; half is its half width across the gun."""
    (y1, z1), (y0, z0) = px((x0, top), (x1, bottom))
    return rbox([p[:, 0] * squash, p[:, 1] - (y0 + y1) / 2, p[:, 2] - (z0 + z1) / 2],
                (half * squash, (y1 - y0) / 2, (z1 - z0) / 2), r)


def _hull(p, x0, x1, top, bottom, half, r, end):
    """Like _bar, with a large radius r along the barrel and a small one, end, at the two ends."""
    (y1, z1), (y0, z0) = px((x0, top), (x1, bottom))
    section = rbox([p[:, 0], p[:, 2] - (z0 + z1) / 2], (half, (z1 - z0) / 2), r)
    return extrude(section, p[:, 1] - (y0 + y1) / 2, (y1 - y0) / 2, end)


def _rect2(p, x0, x1, top, bottom, r):
    (y1, z1), (y0, z0) = px((x0, top), (x1, bottom))
    return rbox([p[:, 1] - (y0 + y1) / 2, p[:, 2] - (z0 + z1) / 2], ((y1 - y0) / 2, (z1 - z0) / 2), r)


HALF = 0.0285  # half width of the body
BORE = px((0, 213))[0][1]
GRIP_POLY = soften(px((112, 262), (200, 255), (300, 262), (286, 325), (264, 400), (238, 455), (236, 478), (252, 492),
                      (250, 526), (160, 524), (78, 528), (62, 500), (74, 440), (106, 375), (136, 325)))
INLAY_POLY = px((184, 304), (248, 304), (249, 345), (203, 482), (110, 482), (114, 448))
GUARD_POLY = soften(px((262, 280), (380, 270), (520, 280), (488, 312), (462, 345), (444, 392), (412, 412), (330, 412),
                       (262, 412), (255, 350)))
TRIGGER_POLY = soften(px((280, 290), (330, 290), (318, 318), (314, 345), (332, 382), (302, 384), (284, 345)), 1)


def _barrel(p):
    return _hull(p, 97, 692, 107, 256, HALF, 0.0210, 0.0070)


def _shell(p):
    """The body without its engraving: what the panels are fitted to."""
    d = _barrel(p)
    d = smin(d, _hull(p, 99, 374, 170, 291, HALF - 0.0006, 0.0150, 0.0060), 0.0030)
    return d


def _grip(p):
    y, z = p[:, 1], p[:, 2]
    return extrude(polygon(y, z, GRIP_POLY), p[:, 0], 0.0205, 0.0105)


def _carve(d, region, depth: float, base, k: float = 0.0012):
    """Sinks region (a 2D field) by depth below the surface base."""
    return smax(d, -np.maximum(region, -(base + depth)), k)


def body(p):
    p = np.abs(p) * [1, 0, 0] + p * [0, 1, 1]
    y, z = p[:, 1], p[:, 2]
    shell = _shell(p)
    d = shell
    # Side panel line, bolt recess, vent.
    panel = _rect2(p, 153, 682, 121, 240, 0.0040)
    d = _carve(d, np.abs(panel) - 0.00055, 0.0011, shell, 0.0012)
    d = _carve(d, _rect2(p, 183, 270, 177, 211, 0.0050), 0.0018, shell)
    bolt = np.sqrt((y - px((252, 0))[0][0]) ** 2 + (z - px((0, 194))[0][1]) ** 2)
    d = smin(d, np.maximum(extrude(bolt - 0.0056, p[:, 0], HALF + 0.0002, 0.0022), -p[:, 0] + 0.015), 0.0008)
    d = _carve(d, _rect2(p, 557, 640, 186, 212, 0.0050), 0.0075, shell, 0.0022)
    # Stock cap behind a dark gap.
    d = smin(d, _bar(p, 92, 106, 128, 268, 0.0215, 0.0025), 0.0010)
    d = np.minimum(d, _hull(p, 50, 99, 121, 273, 0.0245, 0.0180, 0.0085))
    # Blocks under the barrel, with three notches.
    d = smin(d, _hull(p, 360, 462, 235, 305, 0.0235, 0.0070, 0.0030), 0.0012)
    rail = _hull(p, 449, 690, 235, 331, 0.0245, 0.0110, 0.0060)
    for a, b in ((510, 529), (561, 579), (610, 631)):
        rail = _carve(rail, _rect2(p, a, b, 274, 305, 0.0020), 0.0035, rail, 0.0014)
    d = smin(d, rail, 0.0012)
    # Top rail in two steps, sights.
    y0 = px((0, 125))[0][1]
    top = extrude(polygon(y, z, px((203, 135), (203, 98), (216, 82), (337, 82), (337, 135)), 0.0036), p[:, 0], 0.0195, 0.0062)
    top2 = extrude(polygon(y, z, px((333, 135), (333, 83), (415, 83), (430, 98), (440, 135)), 0.0036), p[:, 0], 0.0183, 0.0062)
    d = smin(d, smin(top, top2, 0.0008), 0.0016)
    d = smin(d, _bar(p, 240, 338, 37, 100, 0.0145, 0.0062), 0.0014)
    d = smin(d, _bar(p, 123, 197, 68, 125, 0.0155, 0.0062), 0.0014)
    d = smin(d, _bar(p, 578, 660, 81, 130, 0.0115, 0.0058), 0.0014)
    d = smin(d, _bar(p, 566, 670, 100, 130, 0.0132, 0.0048), 0.0014)
    # Collar in front of the body, round like the muzzle.
    radius = np.sqrt(p[:, 0] ** 2 + (z - BORE) ** 2)
    ya, yb = px((684, 0), (722, 0))
    d = smin(d, extrude(radius - 0.0335, y - (ya[0] + yb[0]) / 2, (ya[0] - yb[0]) / 2, 0.0035), 0.0012)
    # Grip with a rim round the inlay, guard, trigger.
    grip = _grip(p)
    grip = _carve(grip, polygon(y, z, INLAY_POLY, 0.0072) - 0.0012, 0.0012, grip, 0.0022)
    d = smin(d, grip, 0.0060)
    guard = extrude(polygon(y, z, GUARD_POLY), p[:, 0], 0.0120, 0.0055)
    guard = smax(guard, -_rect2(p, 292, 391, 306, 380, 0.0110), 0.0050)
    d = smin(d, guard, 0.0045)
    trigger = polygon(y, z, TRIGGER_POLY)
    d = smin(d, extrude(trigger, p[:, 0], 0.0060, 0.0028), 0.0016)
    return d


def _conform(p, base, region, lift: float, k: float = 0.0026):
    """A panel that follows the surface base, standing lift proud of it."""
    return np.maximum(smax(base - lift, region, k), -(base + 0.0045))


def cream(p):
    p = np.abs(p) * [1, 0, 0] + p * [0, 1, 1]
    y, z = p[:, 1], p[:, 2]
    shell = _barrel(p)
    side = _conform(p, shell, _rect2(p, 313, 504, 150, 235, 0.0068), 0.0022)
    side = np.maximum(side, 0.010 - p[:, 0])
    top = polygon(y, z, px((478, 60), (702, 60), (690, 139), (497, 139)), 0.0030)
    top = _conform(p, shell, top, 0.0020)
    grip = _grip(p)
    inlay = _conform(p, grip, polygon(y, z, INLAY_POLY, 0.0072), 0.0012, 0.0030)
    inlay = np.maximum(inlay, 0.004 - p[:, 0])

    def dome(d, at, r, face):
        cy, cz = px(at)[0]
        ball = np.sqrt((y - cy) ** 2 + (z - cz) ** 2 + ((p[:, 0] - face) * 1.8) ** 2) - r
        return smin(d, np.maximum(ball, 0.006 - p[:, 0]), 0.0006)

    side = dome(side, (465, 192), 0.0055, HALF + 0.0016)
    inlay = dome(inlay, (214, 338), 0.0044, 0.0212)
    inlay = dome(inlay, (160, 447), 0.0052, 0.0212)
    return np.minimum(np.minimum(side, top), inlay)


def muzzle(p):
    y, z = p[:, 1], p[:, 2]
    radius = np.sqrt(p[:, 0] ** 2 + (z - BORE) ** 2)
    ya, yb = px((713, 0), (804, 0))
    d = extrude(radius - 0.0362 - (y - ya[0]) * -0.02, y - (ya[0] + yb[0]) / 2, (ya[0] - yb[0]) / 2, 0.0075)
    return smax(d, 0.0205 - radius, 0.0060)


def bore(p):
    y, z = p[:, 1], p[:, 2]
    radius = np.sqrt(p[:, 0] ** 2 + (z - BORE) ** 2)
    ya, yb = px((716, 0), (775, 0))
    d = extrude(radius - 0.0220, y - (ya[0] + yb[0]) / 2, (ya[0] - yb[0]) / 2, 0.0010)
    d = smax(d, -np.maximum(radius - 0.0150, y - px((735, 0))[0][0]), 0.0015)
    # Dark floors in the vent and the three notches of the lower rail.
    x = np.abs(p[:, 0])
    holes = [(_rect2(p, 554, 643, 183, 215, 0.0050), HALF - 0.0068)]
    holes += [(_rect2(p, a - 3, b + 3, 271, 308, 0.0020), 0.0245 - 0.0030) for a, b in ((510, 529), (561, 579), (610, 631))]
    for region, top in holes:
        d = np.minimum(d, extrude(region, x - top + 0.0020, 0.0020, 0.0004))
    return d


LO, HI = (-0.045, -0.236, -0.130), (0.045, 0.078, 0.076)
VOXEL = 0.00115


@functools.lru_cache(maxsize=1)
def _meshes():
    front = (-0.045, -0.236, -0.045), (0.045, -0.180, 0.045)
    jobs = {"Body": (body, LO, HI), "Cream": (cream, (-0.045, -0.200, -0.115), (0.045, 0.055, 0.050)),
            "Muzzle": (muzzle, *front), "Bore": (bore, (-0.045, -0.236, -0.055), (0.045, -0.100, 0.045))}
    return {name: cached(f"gun_{name}", __file__, lambda j=job: mesh(*j, VOXEL)) for name, job in jobs.items()}


def build(mats: dict, rig) -> list:
    if rig.gun is None:
        return []
    M.variant(mats, "r5_gun", "#272C54", rough=0.38, coat=0.25, kind="paint")
    M.variant(mats, "r5_gun_bore", "#1B1D2C", rough=0.55)
    M.variant(mats, "r5_gun_cream", "#EFD3B4", rough=0.50, coat=0.08, kind="paint")
    M.variant(mats, "r5_gun_orange", "#FB8A12", rough=0.36, coat=0.25, kind="paint")
    table = {"Body": "r5_gun", "Cream": "r5_gun_cream", "Muzzle": "r5_gun_orange", "Bore": "r5_gun_bore"}
    return [to_object(f"R5_Gun_{part}", *data, mats[table[part]], rig.gun) for part, data in _meshes().items()]
