"""Builds the R3 infantry master model: face texture, .blend and .glb per pose, and statistics.

Usage: python tools/art/build_r3.py [--out build/art_r3] [--poses a_pose,hold,run,shoot]

The master model is a look target, not a game asset: nothing here is read by the game or by the
prototype APK. See tools/art/r3/README.md.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

from r3 import face_tex, figure, mats, poses, rig, spec  # noqa: E402


def export(objects, path: str) -> None:
    """Writes a GLB with modifiers applied, turned so the soldier faces -Z as R1 and R2 do."""
    root = bpy.data.objects.new("R3_Infantry", None)
    bpy.context.scene.collection.objects.link(root)
    for obj in objects:
        obj.parent = root
    root.rotation_euler = (0.0, 0.0, math.pi)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [root, *objects]:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_animations=False)
    root.rotation_euler = (0.0, 0.0, 0.0)


def check(name: str, objects, solved) -> list[str]:
    """Geometry rules a pose must keep. Returns the problems found."""
    problems = []
    graph = bpy.context.evaluated_depsgraph_get()
    low, high = 1e9, -1e9
    for obj in objects:
        evaluated = obj.evaluated_get(graph)
        for corner in evaluated.bound_box:
            z = (evaluated.matrix_world @ Vector(corner)).z
            low, high = min(low, z), max(high, z)
    if name == "a_pose":
        if abs(low) > 0.004:
            problems.append(f"feet are {low:+.4f} m from the ground")
        if abs(high - spec.HEIGHT) > 0.012:
            problems.append(f"height is {high:.3f} m, expected {spec.HEIGHT}")
    elif low < -0.006:
        problems.append(f"the model reaches {low:.4f} m below the ground")
    for limb, miss in solved.miss.items():
        if miss > 0.02:
            problems.append(f"{limb} ends {miss:.3f} m short of its target")
    return problems


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="build/art_r3")
    parser.add_argument("--poses", default="a_pose,hold,run,shoot")
    args = parser.parse_args()
    out = os.path.abspath(args.out)
    os.makedirs(os.path.join(out, "model"), exist_ok=True)
    # Godot must never import what lands here, so it cannot reach any export.
    open(os.path.join(out, ".gdignore"), "a", encoding="utf-8").close()
    face_path = os.path.join(out, "model", "r3_face_basecolor.png")
    face_tex.paint(2048).save(face_path)
    stats = {"height": spec.HEIGHT, "face_texture": [2048, 2048], "bpy": bpy.app.version_string,
             "poses": {}}
    failures: list[str] = []
    cages: dict[str, int] = {}
    for name in args.poses.split(","):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        materials = mats.make("color", face_path)
        objects = figure.build(poses.POSES[name], materials)
        tris, verts = figure.count(objects)
        cage = sum(len(obj.data.polygons) for obj in objects)
        layout = {obj.name: len(obj.data.vertices) for obj in objects}
        failures += [f"{name}: {p}" for p in check(name, objects, rig.solve(poses.POSES[name]))]
        for key, size in layout.items():
            if cages.setdefault(key, size) != size:
                failures.append(f"{name}: {key} has {size} cage vertices, {cages[key]} elsewhere")
        blend = os.path.join(out, "model", f"infantry_r3_{name}.blend")
        bpy.ops.file.pack_all()
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=blend, compress=True)
        glb = os.path.join(out, "model", f"infantry_r3_{name}.glb")
        export(objects, glb)
        used = sorted({slot.material.name for obj in objects for slot in obj.material_slots})
        stats["poses"][name] = {
            "objects": len(objects), "cage_faces": cage, "triangles": tris, "vertices": verts,
            "materials": used, "blend_bytes": os.path.getsize(blend),
            "glb_bytes": os.path.getsize(glb),
        }
        print(f"{name}: {len(objects)} objects, {tris} triangles, {verts} vertices, "
              f"{len(used)} materials")
    for step in range(8):
        # The run cycle must keep its feet on or above the ground in every frame.
        bpy.ops.wm.read_factory_settings(use_empty=True)
        pose = poses.run(step / 8)
        objects = figure.build(pose, mats.make("gray"))
        failures += [f"run {step}/8: {p}" for p in check("run", objects, rig.solve(pose))]
    with open(os.path.join(out, "model", "r3_stats.json"), "w", encoding="utf-8") as handle:
        json.dump(stats, handle, indent=2)
        handle.write("\n")
    for failure in failures:
        print(f"FAILED {failure}")
    if failures:
        sys.exit(1)
    print("r3 geometry checks passed")


if __name__ == "__main__":
    main()
