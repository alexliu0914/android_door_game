"""Carries trims with the cloth: points are laid on the rest suit once and then read back from the
same spot of the posed suit, so seams and stitches stay where they were sewn."""

from __future__ import annotations

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc


class Surface:
    """The subdivided suit as arrays."""

    def __init__(self, obj) -> None:
        graph = bpy.context.evaluated_depsgraph_get()
        graph.update()
        shell = obj.evaluated_get(graph)
        mesh = shell.to_mesh()
        n = len(mesh.vertices)
        self.co = np.empty(n * 3)
        mesh.vertices.foreach_get("co", self.co)
        self.co = self.co.reshape(-1, 3)
        self.normal = np.empty(n * 3)
        mesh.vertices.foreach_get("normal", self.normal)
        self.normal = self.normal.reshape(-1, 3)
        self.faces = np.empty(len(mesh.loops), dtype=np.int32)
        mesh.loops.foreach_get("vertex_index", self.faces)
        self.faces = self.faces.reshape(-1, 4)
        shell.to_mesh_clear()

    def tree(self) -> BVHTree:
        return BVHTree.FromPolygons([Vector(p) for p in self.co], self.faces.tolist())


class Binding:
    """Finds spots on the rest surface; at() gives them on a posed one."""

    def __init__(self, rest: Surface, posed: Surface) -> None:
        self.rest, self.posed = rest, posed
        self.bvh = rest.tree()

    def spots(self, points) -> tuple[np.ndarray, np.ndarray]:
        """Nearest place on the rest suit of each point: vertex indices and weights."""
        index, weight = [], []
        for p in points:
            where, _, face, _ = self.bvh.find_nearest(Vector(p))
            ids = self.rest.faces[face]
            index.append(ids)
            weight.append(poly_3d_calc([Vector(self.rest.co[i]) for i in ids], where))
        return np.array(index), np.array(weight)

    def at(self, spots, posed: bool = True) -> tuple[np.ndarray, np.ndarray]:
        surface = self.posed if posed else self.rest
        index, weight = spots
        p = (surface.co[index] * weight[..., None]).sum(axis=1)
        n = (surface.normal[index] * weight[..., None]).sum(axis=1)
        return p, n / np.linalg.norm(n, axis=1)[:, None]

    def lay(self, points, posed: bool = True):
        return self.at(self.spots(points), posed)


def resample(points, step: float) -> np.ndarray:
    points = np.asarray(points, float)
    length = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))]
    at = np.linspace(0.0, length[-1], max(int(round(length[-1] / step)), 2) + 1)
    return np.column_stack([np.interp(at, length, points[:, k]) for k in range(3)])
