"""Pictures and silhouettes of posed triangle meshes with numpy alone, because no GPU is at hand and the checks need the
same back-face rule as the game's shader. The high-poly soldier is drawn as points, the low-poly one as triangles.

Colours come from the nearest high-poly point of the same part, and so do the normals: that is what a good bake shows.
"""

from __future__ import annotations

import math

import numpy as np

from . import skeleton as sk
from . import weights

VIEWS = {"front": (0, 4), "q45": (45, 8), "sideL": (90, 4), "back45": (135, 10), "back": (180, 6), "back45r": (225, 10), "side": (270, 4),
         "q45r": (315, 8), "game": (180, 32), "game40": (180, 40)}
CENTRE = np.array([0.0, 0.0, 0.42])
SUN = np.array([-0.45, 0.45, 0.77])
FILL = np.array([0.5, -0.75, 0.45])
SKY = np.array([206.0, 210.0, 206.0])


def axes(view) -> tuple:
    azimuth, elevation = VIEWS[view] if isinstance(view, str) else view
    a, e = math.radians(azimuth), math.radians(elevation)
    toward = np.array([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])
    right = np.array([math.cos(a), math.sin(a), 0.0])
    return right, np.cross(toward, right), toward


class Shape:
    """Triangles with skin weights. color and detail (a rest-pose normal) are given per vertex or found per pixel."""

    def __init__(self, co, tri, bones, weight, normal=None, part=None) -> None:
        self.co, self.tri, self.bones, self.weight = co, np.asarray(tri), bones, weight
        self.normal, self.part = normal, part  # normal: per triangle corner (t, 3, 3)

    def posed(self, posed: dict | None) -> np.ndarray:
        return self.co if posed is None else weights.skin(self.co, self.bones, self.weight, posed)


def raster(co: np.ndarray, tri: np.ndarray, view, size: int, span: float, cull: bool = True, centre=CENTRE) -> tuple:
    """Per pixel: the nearest triangle (or -1), its barycentric shares and its depth."""
    right, up, toward = axes(view)
    unit = size / span
    p = co - centre
    x, y, d = (p @ right) * unit + size / 2, size / 2 - (p @ up) * unit, p @ toward
    a, b, c = (tri[:, k] for k in range(3))
    area = (x[b] - x[a]) * (y[c] - y[a]) - (x[c] - x[a]) * (y[b] - y[a])
    keep = np.where(area < -1e-9 if cull else np.abs(area) > 1e-9)[0]
    best, depth, share = np.full((size, size), -1), np.full((size, size), -9.0), np.zeros((size, size, 3))
    for t in keep:
        xs, ys, ds = x[tri[t]], y[tri[t]], d[tri[t]]
        x0, x1 = max(math.ceil(xs.min() - 0.5), 0), min(math.floor(xs.max() - 0.5), size - 1)
        y0, y1 = max(math.ceil(ys.min() - 0.5), 0), min(math.floor(ys.max() - 0.5), size - 1)
        if x0 > x1 or y0 > y1:
            continue
        gx, gy = np.arange(x0, x1 + 1) + 0.5, (np.arange(y0, y1 + 1) + 0.5)[:, None]
        w1 = ((gx - xs[0]) * (ys[2] - ys[0]) - (xs[2] - xs[0]) * (gy - ys[0])) / area[t]
        w2 = ((xs[1] - xs[0]) * (gy - ys[0]) - (gx - xs[0]) * (ys[1] - ys[0])) / area[t]
        w0 = 1.0 - w1 - w2
        z = w0 * ds[0] + w1 * ds[1] + w2 * ds[2]
        window = (slice(y0, y1 + 1), slice(x0, x1 + 1))
        hit = (w0 >= -1e-9) & (w1 >= -1e-9) & (w2 >= -1e-9) & (z > depth[window])
        best[window][hit], depth[window][hit] = t, z[hit]
        share[window][hit] = np.stack([w0, w1, w2], -1)[hit]
    return best, share, depth


def light(normal: np.ndarray, color: np.ndarray, toward) -> np.ndarray:
    glow = 0.42 + 0.66 * np.clip(normal @ SUN, 0, 1) + 0.18 * np.clip(normal @ FILL, 0, 1)
    glow *= 0.78 + 0.22 * np.clip(normal @ toward, 0, 1) ** 0.5
    return np.clip(color * glow[:, None], 0, 1) ** (1 / 2.2) * 255.0


def draw(shape: Shape, posed, view, size: int, span: float = 1.0, paint=None, factor: int = 2, centre=CENTRE) -> np.ndarray:
    """paint(rest points, triangle ids, smooth rest normals) gives (linear colours, rest normals) for the pixels."""
    big, co = size * factor, shape.posed(posed)
    best, share, _ = raster(co, shape.tri, view, big, span, True, centre)
    ys, xs = np.where(best >= 0)
    t, w = best[ys, xs], share[ys, xs]
    rest = np.einsum("nk,nkj->nj", w, shape.co[shape.tri[t]])
    normal = np.einsum("nk,nkj->nj", w, shape.normal[t])
    color, normal = paint(rest, t, normal)
    if posed is not None:  # turned by the pixel's heaviest corner's bones; good enough to judge by
        corner = shape.tri[t, w.argmax(1)]
        m = np.array([posed[b] for b in sk.BONES])[:, :3, :3]
        normal = sum(np.einsum("nij,nj->ni", m[shape.bones[corner, k]], normal) * shape.weight[corner, k : k + 1] for k in range(2))
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    image = np.tile(SKY, (big, big, 1))
    image[ys, xs] = light(normal, color, axes(view)[2])
    return image.reshape(size, factor, size, factor, 3).mean((1, 3)).astype(np.uint8)


def splat(co: np.ndarray, view, size: int, span: float, radius: int = 1, centre=CENTRE) -> tuple[np.ndarray, np.ndarray]:
    """The nearest point per pixel (or -1) of a dense cloud, each drawn as a small square, and the depth."""
    right, up, toward = axes(view)
    unit, p = size / span, co - centre
    x, y, d = ((p @ right) * unit + size / 2).astype(int), (size / 2 - (p @ up) * unit).astype(int), p @ toward
    order = np.argsort(d, kind="stable")
    x, y = x[order], y[order]
    best = np.full(size * size, -1)
    near = np.full(size * size, -9.0)
    for dx in range(-radius, radius + 1):
        for dy in range(-radius, radius + 1):
            u, v = x + dx, y + dy
            ok = (u >= 0) & (v >= 0) & (u < size) & (v < size)
            top = np.full(size * size, -1)
            top[(v * size + u)[ok]] = order[ok]
            hit = np.where(top >= 0)[0]
            hit = hit[d[top[hit]] > near[hit]]
            near[hit], best[hit] = d[top[hit]], top[hit]
    return best.reshape(size, size), near.reshape(size, size)


class Cloud:
    """The high-poly soldier as evenly spread points, dense enough that its outline has no gaps."""

    def __init__(self, source, spacing: float = 0.0016) -> None:
        rng, co, bones, weight = np.random.default_rng(1), [], [], []
        for name, (v, tri) in source.mesh.items():
            p = v[tri]
            area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
            pick = np.repeat(np.arange(len(tri)), rng.poisson(area / spacing**2 * 2.0))
            co.append(np.einsum("nk,nkj->nj", rng.dirichlet([1, 1, 1], len(pick)), p[pick]))
            for store, value in zip((bones, weight), weights.at(weights.part_of(name), co[-1])):
                store.append(value)
        self.co, self.bones, self.weight = np.concatenate(co), np.concatenate(bones), np.concatenate(weight)

    def posed(self, posed: dict | None) -> np.ndarray:
        return self.co if posed is None else weights.skin(self.co, self.bones, self.weight, posed)
