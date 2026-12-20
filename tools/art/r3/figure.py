"""Assembles the R3 infantry in a pose."""

from __future__ import annotations

import bpy

from . import body, gear, head, weapon
from .rig import Pose, solve


def clear_scene() -> None:
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras,
                  bpy.data.lights):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def build(pose: Pose, mats: dict, with_gun: bool = True, parts: str = "all") -> list:
    """Creates the soldier's objects and returns them. parts 'weapon' builds only the gun."""
    rig = solve(pose)
    objects: list = []

    def add(made) -> None:
        objects.extend(made if isinstance(made, (list, tuple)) else [made])

    if parts != "weapon":
        add(body.build_torso(mats, rig.torso))
        add(body.build_collar(mats, rig.torso))
        add(body.build_seam(mats, rig.torso))
        add(gear.build_belt(mats, rig.torso))
        add(gear.build_straps(mats, rig.torso))
        add(gear.build_pack(mats, rig.torso))
        add(gear.build_cape(mats, rig.torso, pose.cape_lift))
        add(head.build_head(mats, rig.head))
        add(head.build_hair(mats, rig.head))
        add(head.build_helmet(mats, rig.head))
        add(head.build_ears(mats, rig.head))
        for side in (1, -1):
            add(body.build_arm(rig, side, mats))
            add(body.build_leg(rig, side, mats))
            add(body.build_boot(rig, side, mats))
    if rig.gun is not None and with_gun:
        add(weapon.build(mats, rig.gun))
    return objects


def count(objects) -> tuple[int, int]:
    """Triangles and vertices after modifiers."""
    graph = bpy.context.evaluated_depsgraph_get()
    tris = verts = 0
    for obj in objects:
        mesh = obj.evaluated_get(graph).to_mesh()
        mesh.calc_loop_triangles()
        tris += len(mesh.loop_triangles)
        verts += len(mesh.vertices)
        obj.evaluated_get(graph).to_mesh_clear()
    return tris, verts
