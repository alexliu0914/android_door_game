"""Ambient occlusion per vertex, for the R2 model's optional shading (P4-A6.0-R2).

Each vertex looks along a fixed set of directions over its normal's hemisphere and asks how much
of it the soldier's own triangles and the ground block within `reach`. 1 is open, lower is
darker. Fixed directions, no random numbers: the same mesh always gets the same values.
"""

from __future__ import annotations

import math

import numpy as np


def _hemisphere(count: int) -> np.ndarray:
    """Cosine-weighted directions about +z, on a Fibonacci spiral."""
    i = np.arange(count) + 0.5
    r = np.sqrt(i / count)
    theta = i * math.pi * (3.0 - math.sqrt(5.0))
    return np.stack([r * np.cos(theta), r * np.sin(theta), np.sqrt(1.0 - r * r)], axis=1)


def _basis(n: np.ndarray) -> np.ndarray:
    ref = np.array([0.0, 1.0, 0.0]) if abs(n[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(ref, n)
    u /= np.linalg.norm(u)
    return np.stack([u, np.cross(n, u), n])


def vertex_ao(pos: np.ndarray, nrm: np.ndarray, tris: np.ndarray, rays: int = 40, reach: float = 0.22):
    v0 = pos[tris[:, 0]]
    e1 = pos[tris[:, 1]] - v0
    e2 = pos[tris[:, 2]] - v0
    local = _hemisphere(rays)
    out = np.ones(len(pos))
    for i in range(len(pos)):
        dirs = local @ _basis(nrm[i])
        origin = pos[i] + nrm[i] * 2e-3
        # Moller-Trumbore, every ray against every triangle.
        pvec = np.cross(dirs[:, None, :], e2[None, :, :])
        det = np.einsum("tj,rtj->rt", e1, pvec)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        tvec = origin - v0
        u = np.einsum("tj,rtj->rt", tvec, pvec) * inv
        qvec = np.cross(tvec, e1)
        v = np.einsum("rj,tj->rt", dirs, qvec) * inv
        t = np.einsum("tj,tj->t", e2, qvec)[None, :] * inv
        hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-4) & (t < reach)
        nearest = np.where(hit, t, reach).min(axis=1)
        # The ground under the feet.
        down = dirs[:, 1] < -1e-6
        ground = np.where(down, origin[1] / np.where(down, -dirs[:, 1], 1.0), reach)
        nearest = np.minimum(nearest, np.clip(ground, 0.0, reach))
        out[i] = 1.0 - float(np.mean(1.0 - nearest / reach))
    return out
