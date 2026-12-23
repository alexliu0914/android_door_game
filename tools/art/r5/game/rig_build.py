"""Builds the soldier's rig file: high-poly soldier, armature, controllers and all clips, and exports a test GLB.

  python game/rig_build.py --out <folder> [--no-soldier]     writes <folder>/infantry_r5_rig.blend and draft.glb

Every clip exists twice in the .blend: CTRL_<name> drives the controllers through the constraints (edit this one), and
<name> is that motion baked to plain keys on the output bones, which is what the game gets.
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from bpy_extras import anim_utils
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from game import clips  # noqa: E402
from game import skeleton as sk  # noqa: E402

TRUNK = ("root", "hips", "spine", "chest", "neck", "head", "shoulder_L", "shoulder_R", "pack", "cape_back", "palm_L", "fist_L")


def write_action(arm, name: str, keys: dict) -> bpy.types.Action:
    """keys: bone -> one matrix_basis per frame. Linear keys, because the game blends linearly between frames too."""
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    slot = action.slots.new(id_type="OBJECT", name=arm.name)
    bag = anim_utils.action_ensure_channelbag_for_slot(action, slot)
    for bone, matrices in keys.items():
        parts = [Matrix(m).decompose() if abs(np.linalg.det(m[:3, :3])) > 1e-9 else (Matrix(m).to_translation(), None, (0.0, 0.0, 0.0))
                 for m in matrices]
        turns = [q if q is not None else (1.0, 0.0, 0.0, 0.0) for _, q, _ in parts]
        for i in range(1, len(turns)):  # neighbours on the same side of the sphere, or the blend takes the long way
            if sum(a * b for a, b in zip(turns[i - 1], turns[i])) < 0.0:
                turns[i] = tuple(-v for v in turns[i])
        for path, rows in (("location", [p[0] for p in parts]), ("rotation_quaternion", turns), ("scale", [p[2] for p in parts])):
            _curves(bag, f'pose.bones["{bone}"].{path}', bone, np.array([tuple(r) for r in rows]))
    return action


def _curves(bag, path: str, group: str, rows: np.ndarray) -> None:
    for axis in range(rows.shape[1]):
        curve = bag.fcurves.new(path, index=axis, group_name=group)
        curve.keyframe_points.add(len(rows))
        curve.keyframe_points.foreach_set("co", np.column_stack([np.arange(len(rows)), rows[:, axis]]).ravel())
        curve.keyframe_points.foreach_set("interpolation", np.ones(len(rows), int))
        curve.update()


def use(arm, action) -> None:
    arm.animation_data_create()
    arm.animation_data.action = action
    if action is not None:
        arm.animation_data.action_slot = action.slots[0]
        bpy.context.scene.frame_start, bpy.context.scene.frame_end = 0, int(action.frame_range[1])


def _free(name: str) -> tuple:
    """The sides whose arm is keyed joint by joint, because its hand is off the gun."""
    return tuple(clips.CLIPS[name].make(1.0).hands)


def control_action(arm, name: str) -> bpy.types.Action:
    """The clip as an animator would key it: trunk, controllers, and joint keys for an arm that swings free."""
    free, rest = _free(name), {b.name: np.array(b.matrix_local) for b in arm.data.bones}
    joints = [f"{bone}_{tag}" for side, tag in sk.SIDES if side in free for bone in ("upper_arm", "forearm", "hand")]
    keys: dict = {bone: [] for bone in (*TRUNK, *sk.CONTROLS, *joints)}
    for (body, _), posed in zip(clips.bodies(name), clips.deltas(name)):
        plain, held = sk.basis(posed), sk.controls(body)
        for bone in keys:
            keys[bone].append(np.linalg.inv(rest[bone]) @ held[bone] if bone in held else plain[bone])
    action = write_action(arm, f"CTRL_{name}", keys)
    bag = anim_utils.action_ensure_channelbag_for_slot(action, action.slots[0])
    for side, tag in sk.SIDES:
        on = 0.0 if side in free else 1.0
        rows = [(f"forearm_{tag}", "IK", on), (f"hand_{tag}", "Copy Rotation", on)]
        rows += [("ctrl_hand_L", "hold_gun", 0.0 if 1 in free else 1.0)] if side > 0 else []
        for bone, constraint, value in rows:
            _curves(bag, f'pose.bones["{bone}"].constraints["{constraint}"].influence', bone, np.array([[value]]))
    return action


def bake(arm, action, frames: int, fist: bool) -> list:
    """Reads the constrained skeleton frame by frame and gives one set of deltas per key. Joints, hands, feet and the
    gun come from Blender's solver; the limbs' roll is set anew, since the solver rolls a bone about its own axis."""
    use(arm, action)
    sk.solve_live(arm, True)
    base, bones, out = sk.rest(), sk.rest_bones(), []
    for frame in range(frames + 1):
        bpy.context.scene.frame_set(frame)
        pose = arm.pose.bones
        d = {name: np.array(pose[name].matrix) @ np.linalg.inv(m) for name, (m, _) in bones.items()}
        arms, legs = {}, {}
        for side, tag in sk.SIDES:
            arms[side] = (sk.at(d[f"shoulder_{tag}"], base.arms[side][0]), np.array(pose[f"forearm_{tag}"].head),
                          np.array(pose[f"hand_{tag}"].head), d[f"hand_{tag}"] @ base.arms[side][3])
            legs[side] = (sk.at(d["hips"], base.legs[side][0]), np.array(pose[f"shin_{tag}"].head),
                          np.array(pose[f"foot_{tag}"].head), d[f"foot_{tag}"] @ base.legs[side][3])
        still = np.linalg.inv(d["chest"])
        out.append(sk.deltas(sk.Body(d["hips"], d["spine"], d["chest"], d["neck"], d["head"], arms, legs,
                                     still @ d["pack"], still @ d["cape_back"], fist)))
    return out


def clip_actions(arm) -> dict:
    """Both actions of every clip. Returns how far the baked bones are from the clip as it was computed, in millimetres."""
    apart, spots = {}, np.array([[0.0, 0.0, 0.0], [0.1, 0.1, 0.4], [-0.1, -0.2, 0.8]])
    for name, clip in clips.CLIPS.items():
        baked = bake(arm, control_action(arm, name), clip.frames, clips.bodies(name)[0][0].fist)
        if clip.loop:
            baked[-1] = baked[0]
        apart[name] = round(1000.0 * max(np.linalg.norm(sk.at(d[b], p) - sk.at(w[b], p)) for d, w in zip(baked, clips.deltas(name))
                                         for b in sk.BONES for p in spots if not (b in ("palm_L", "fist_L"))), 3)
        rows = [sk.basis(d) for d in baked]
        write_action(arm, name, {bone: [r[bone] for r in rows] for bone in sk.BONES})
    use(arm, None)
    return apart


def export(arm, meshes: list, path: Path) -> None:
    """The contract's GLB: one armature, one mesh, the ten baked clips."""
    use(arm, None)
    sk.solve_live(arm, False)
    for bone in arm.pose.bones:
        bone.matrix_basis = Matrix()
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (arm, *meshes):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    # The exporter takes every action that fits the armature, so the controllers' versions leave the file for a moment.
    extra = [a for a in bpy.data.actions if a.name not in clips.CLIPS]
    with tempfile.TemporaryDirectory(dir=path.parent) as work:
        store = f"{work}/controls.blend"
        bpy.data.libraries.write(store, set(extra), fake_user=True)
        for action in extra:
            bpy.data.actions.remove(action)
        _gltf(path)
        with bpy.data.libraries.load(store) as (inside, wanted):
            wanted.actions = list(inside.actions)
    for action in wanted.actions:
        action.use_fake_user = True


def _gltf(path: Path) -> None:
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
        export_animations=True, export_animation_mode="ACTIONS", export_force_sampling=True, export_frame_range=False,
        export_optimize_animation_size=False, export_optimize_animation_keep_anim_armature=True,
        export_def_bones=True, export_influence_nb=4, export_all_influences=False, export_anim_slide_to_zero=False)


def crude_mesh(arm, soldier: list, ratio: float = 0.012):
    """A decimated soldier with vertex colours, only to try the clips in the game before the real low-poly exists."""
    from game import weights
    from game.render_anim import Cloud

    graph = bpy.context.evaluated_depsgraph_get()
    made = []
    for source in soldier:
        if any(k in source.name for k in ("Stitch", "Seam", "Rivets", "Tread", "Lash", "Tongue", "Teeth", "Plug", "Loops", "Bore")):
            continue
        mesh = bpy.data.meshes.new_from_object(source.evaluated_get(graph))
        obj = bpy.data.objects.new("crude", mesh)
        obj.matrix_world = source.matrix_world.copy()
        bpy.context.scene.collection.objects.link(obj)
        color = Cloud([source]).color.mean(0)
        layer = mesh.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
        layer.data.foreach_set("color", np.tile([*color, 1.0], (len(mesh.vertices), 1)).ravel())
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = max(ratio, min(1.0, 60.0 / max(len(mesh.polygons) * 2, 1)))
        obj["name_from"] = source.name
        made.append(obj)
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    for obj in made:
        obj.data = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
        obj.modifiers.clear()
        world = np.array(obj.matrix_world)
        co = np.array([v.co for v in obj.data.vertices]) @ world[:3, :3].T + world[:3, 3]
        bones, weight = weights.at(weights.part_of(obj["name_from"]), co)
        for index in np.unique(bones[weight > 0.0]):
            group = obj.vertex_groups.new(name=sk.BONES[index])
            for i in np.where((weight * (bones == index)).sum(1) > 0.0)[0]:
                group.add([int(i)], float((weight * (bones == index)).sum(1)[i]), "REPLACE")
    bpy.ops.object.select_all(action="DESELECT")
    for obj in made:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = made[0]
    bpy.ops.object.join()
    crude = made[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    crude.name = crude.data.name = "infantry_r5_draft"
    material = bpy.data.materials.new("infantry_r5_draft")
    material.use_nodes = True
    node = material.node_tree.nodes.new("ShaderNodeVertexColor")
    node.layer_name = "Color"
    shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    material.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    crude.data.materials.clear()
    crude.data.materials.append(material)
    crude.data.uv_layers.new(name="UVMap") if not crude.data.uv_layers else None
    crude.parent = arm
    crude.modifiers.new("Armature", "ARMATURE").object = arm
    return crude


def stats() -> dict:
    """What the game needs to know about the skeleton and the clips, in GLB axes (Y up, facing +Z)."""
    muzzle, joints = sk.muzzle_rest(), {name: round(float(m[2, 3]), 4) for name, (m, _) in sk.rest_bones().items()}
    return {
        "bones": list(sk.BONES), "joint_rest_heights": joints,
        "clips": {name: {"frames": c.frames, "loop": c.loop, "ground_speed": round(c.speed, 3)} for name, c in clips.CLIPS.items()},
        "muzzle": {"bone": "weapon", "point": [round(float(v), 5) for v in (muzzle[0], muzzle[2], -muzzle[1])]},
        "left_hand": {name: "fist_L" if clips.bodies(name)[0][0].fist else "palm_L" for name in clips.CLIPS},
        "shot_interval_frames": clips.SHOT, "recoil": list(clips.KICK),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    import r5_main
    from bust import figure
    from game import weights

    figure.clear_scene()
    bpy.context.scene.render.fps = sk.FPS
    soldier = weights.bind_soldier(r5_main.materials(False, out))
    arm = sk.build_armature()
    print("controllers against the computed clips, mm:", clip_actions(arm))
    sk.set_pose(arm, {bone: np.eye(4) for bone in sk.BONES})
    crude = crude_mesh(arm, soldier)
    for obj in soldier:
        weights.bind(obj, arm)
    export(arm, [crude], out / "draft.glb")
    (out / "rig_stats.json").write_text(json.dumps(stats(), indent=1))
    crude.data.calc_loop_triangles()
    print(f"draft: {len(crude.data.loop_triangles)} triangles, {len(crude.data.vertices)} vertices")
    crude.hide_render = True
    crude.hide_set(True)
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(out / "infantry_r5_rig.blend"))


if __name__ == "__main__":
    main()
