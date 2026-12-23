"""The blue one-piece uniform with its collar, seams, belt loops and thigh pockets."""

from __future__ import annotations

import bpy
import numpy as np

from bust import mats as M

from bust.rig import Pose, solve

from . import suit_cage, suit_folds, suit_loops, suit_pocket, suit_skin, suit_trim
from .suit_bind import Binding, Surface


def _mesh_object(name: str, co, faces, material, matrix=None):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(p) for p in co], [], [tuple(int(i) for i in f) for f in faces])
    mesh.materials.append(material)
    mesh.shade_smooth()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if matrix is not None:
        obj.matrix_world = matrix
    mod = obj.modifiers.new("Subdivision", "SUBSURF")
    mod.levels = mod.render_levels = 2
    return obj


def build(mats, rig) -> list:
    cloth = M.variant(mats, "suit", "#053799", rough=0.42, coat=0.10, kind="grain", level=0.22)
    thread = M.variant(mats, "suit_thread", "#062B7A", rough=0.7)
    node = cloth.node_tree.nodes["Principled BSDF"]
    if cloth is not mats["helmet"]:
        node.inputs["Specular IOR Level"].default_value = 0.34
    mats["uniform"] = cloth  # the collar clasp of the cape part is cut from the same cloth
    cage = suit_cage.build()
    skin = suit_skin.Skin(cage)
    normal = suit_cage.normals(cage.co, cage.faces)

    def shape(bends):
        push = suit_folds.displacement(cage, normal, skin.flex(bends))
        rest = cage.co + normal * push[:, None]
        co = skin.hem(rest, skin.pose(rest, bends), bends)
        boxes = [suit_pocket.Box(side, bends[side][1]) for side in (1, -1)]
        for box in boxes:
            box.settle(co, skin.limb[box.side])
            co = box.press(co, skin.limb[box.side], skin.fill[box.side])
        return co, boxes

    bends = skin.bends(rig)
    posed, boxes = shape(bends)
    body = _mesh_object("R5_Suit", posed, cage.faces, cloth, rig.torso)
    for name, weights in skin.joint.items():
        group = body.vertex_groups.new(name=name.replace("-1", "_R").replace("1", "_L"))
        for i in np.where(weights > 1e-3)[0]:
            group.add([int(i)], float(weights[i]), "REPLACE")
    rest = _mesh_object("R5_SuitRest", shape(skin.bends(solve(Pose())))[0], cage.faces, cloth)
    bind = Binding(Surface(rest), Surface(body))
    data = rest.data
    bpy.data.objects.remove(rest, do_unlink=True)
    bpy.data.meshes.remove(data)
    tailor = suit_trim.Tailor(bind, mats, cloth, thread, rig.torso, cage.co[cage.middle()])
    suit_trim.seams(tailor)
    made = [body, *suit_trim.collar(tailor), *suit_loops.build(tailor), *suit_pocket.build(tailor, boxes[0]),
            *suit_pocket.build(tailor, boxes[1])]
    return made + tailor.finish()
