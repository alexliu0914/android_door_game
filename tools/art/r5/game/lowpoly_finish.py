"""Turns the low-poly pieces into one Blender object: skin weights, normals, UV atlas, part ids."""

from __future__ import annotations

import math
from collections import defaultdict

import bmesh
import bpy
import numpy as np

from . import skeleton as sk
from . import weights
from .lowpoly_fit import PARTS, Piece, unit, weight_part

BEND = 62.0  # degrees between two faces from which on their edge is hard, unless the piece says otherwise
GAP = 0.0060  # of the atlas round every island; lowpoly_check.py measures what is left between two of them
GLOVES = ("palm", "fist", "glove_R")  # soft all over, however sharply a closed fist folds


class Joined:
    """All pieces in one set of arrays. Faces are triangles; loops run three per triangle."""

    def __init__(self, pieces: list) -> None:
        co, tri, part, density, seams, hard, bones, weight, start = [], [], [], [], set(), set(), [], [], 0
        for piece in pieces:
            t = piece.triangles()
            co.append(np.array(piece.co))
            tri.append(t + start)
            part += [PARTS.index(piece.part)] * len(t)
            density += [piece.density] * len(t)
            seams |= {(a + start, b + start) for a, b in piece.seams}
            hard |= {(a + start, b + start) for a, b in piece.hard}
            b, w = weights.at(weight_part(piece.part), co[-1])
            bones.append(b)
            weight.append(w)
            start += len(piece.co)
        self.co, self.tri = np.concatenate(co), np.concatenate(tri)
        self.part, self.density = np.array(part), np.array(density)
        self.bones, self.weight = np.concatenate(bones), np.concatenate(weight)
        self.seams, self.hard = seams, hard
        self._drop_unused()
        self._creases()
        self.normal = self._normals()

    def _drop_unused(self) -> None:
        used, tri = np.unique(self.tri, return_inverse=True)
        self.tri = tri.reshape(-1, 3)
        to = {int(v): i for i, v in enumerate(used)}
        self.co, self.bones, self.weight = self.co[used], self.bones[used], self.weight[used]
        self.seams, self.hard = ({(to[a], to[b]) for a, b in edges if a in to and b in to} for edges in (self.seams, self.hard))

    def _creases(self) -> None:
        """Hard edges need a cut in the UV map, or the two sides' tangents would meet in one texel."""
        p = self.co[self.tri]
        self.flat = unit(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]))
        beside = defaultdict(list)
        for t, ids in enumerate(self.tri.tolist()):
            for k in range(3):
                a, b = ids[k], ids[(k + 1) % 3]
                beside[min(a, b), max(a, b)].append(t)
        self.beside = beside
        limit = math.cos(math.radians(BEND))
        for edge, faces in beside.items():
            soft = PARTS[self.part[faces[0]]] in GLOVES
            if len(faces) == 2 and not soft and self.flat[faces[0]] @ self.flat[faces[1]] < limit:
                self.hard.add(edge)
        self.seams |= self.hard

    def _normals(self) -> np.ndarray:
        """Per corner: the mean of the faces round the vertex that no hard edge parts from it, by their angle and area."""
        corners = defaultdict(list)
        for t, ids in enumerate(self.tri.tolist()):
            for k, v in enumerate(ids):
                corners[v].append((t, k))
        p = self.co[self.tri]
        area = np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
        out = np.zeros((len(self.tri), 3, 3))
        for v, around in corners.items():
            group = {t: t for t, _ in around}

            def root(t: int) -> int:
                while group[t] != t:
                    t = group[t]
                return t

            for t, _ in around:
                for w in self.tri[t]:
                    edge = (min(v, int(w)), max(v, int(w)))
                    if w != v and edge not in self.hard:
                        for other in self.beside[edge]:
                            group[root(other)] = root(t)
            total = defaultdict(lambda: np.zeros(3))
            for t, k in around:
                a, b = unit(p[t, (k + 1) % 3] - p[t, k]), unit(p[t, (k + 2) % 3] - p[t, k])
                total[root(t)] += self.flat[t] * area[t] ** 0.5 * math.acos(float(np.clip(a @ b, -1, 1)))
            for t, k in around:
                out[t, k] = unit(total[root(t)])
        return out


def islands(tri: np.ndarray, uv: np.ndarray) -> np.ndarray:
    """Per triangle the number of its UV island. Triangles that share an edge in the map belong together."""
    key, group = np.round(uv, 5), np.arange(len(tri))

    def root(t: int) -> int:
        while group[t] != t:
            group[t] = group[group[t]]
            t = group[t]
        return t

    seen: dict = {}
    for t in range(len(tri)):
        for k in range(3):
            ends = sorted((int(tri[t, i]), *key[t, i]) for i in (k, (k + 1) % 3))
            group[root(t)] = root(seen.setdefault(tuple(map(tuple, ends)), t))
    return np.unique([root(t) for t in range(len(tri))], return_inverse=True)[1]


def unwrap(obj, joined: Joined) -> None:
    """Cuts the mesh along its seams, gives every island its share of texels and packs them."""
    mesh = obj.data
    mesh.uv_layers.new(name="UVMap")
    bpy.ops.object.select_all(action="DESELECT")  # or the high-poly eyes, if selected, would claim their share of the atlas
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    for edge in bm.edges:
        a, b = (v.index for v in edge.verts)
        edge.seam = (min(a, b), max(a, b)) in joined.seams
    bm.to_mesh(mesh)
    bm.free()
    mesh.polygons.foreach_set("select", np.ones(len(mesh.polygons), bool))
    mesh.update()

    def edit(work) -> None:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        work()
        bpy.ops.object.mode_set(mode="OBJECT")

    edit(lambda: bpy.ops.uv.unwrap(method="MINIMUM_STRETCH", margin=0.0))
    edit(bpy.ops.uv.average_islands_scale)
    uv = np.empty(len(mesh.loops) * 2)
    mesh.uv_layers[0].data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 3, 2)
    a, b = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    island = islands(joined.tri, uv)
    turned = np.bincount(island, a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]) < 0.0  # the solver may hand back an island as its mirror image
    uv = uv * np.where(turned[island], -1.0, 1.0)[:, None, None] ** [1, 0] * joined.density[:, None, None]
    mesh.uv_layers[0].data.foreach_set("uv", uv.ravel())
    edit(lambda: bpy.ops.uv.pack_islands(
        rotate=True, scale=True, margin_method="FRACTION", margin=GAP, shape_method="CONCAVE"))


def to_object(joined: Joined, name: str):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(joined.co.tolist(), [], joined.tri.tolist())
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    ids = mesh.attributes.new("part_id", "INT", "FACE")
    ids.data.foreach_set("value", joined.part.astype(np.int32))
    unwrap(obj, joined)
    mesh.shade_smooth()
    mesh.normals_split_custom_set(joined.normal.reshape(-1, 3).tolist())
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    mesh.materials.append(material)
    for index in np.unique(joined.bones[joined.weight > 0.0]):
        group = obj.vertex_groups.new(name=sk.BONES[index])
        share = (joined.weight * (joined.bones == index)).sum(1)
        for i in np.where(share > 0.0)[0]:
            group.add([int(i)], float(share[i]), "REPLACE")
    obj["parts"] = list(PARTS)
    return obj
