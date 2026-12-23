"""Renders the R3 infantry review pictures and video frames with Blender Cycles (offline).

Usage: python tools/art/render_r3.py [--out build/art_r3] [--only name,name] [--samples 128]
                                     [--size 1600] [--clips turntable,run,shoot] [--no-stills]

Every picture this writes is an offline Cycles render of the generated model. None is a game
frame, and render time says nothing about game performance.
"""

from __future__ import annotations

import argparse
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

from r3 import figure, mats, poses, rig, spec, studio, weapon  # noqa: E402

# name: (materials, pose, azimuth, elevation, target, ortho scale or None, lens)
STILLS = {
    "02_R3_gray_front": ("gray", "a_pose", 0.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "03_R3_gray_side": ("gray", "a_pose", 270.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "04_R3_gray_back": ("gray", "a_pose", 180.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "extra_R3_gray_45": ("gray", "a_pose", 40.0, 8.0, (0, 0, 0.43), None, 85),
    "extra_R3_gray_back45": ("gray", "a_pose", 140.0, 10.0, (0, 0, 0.43), None, 85),
    "05_R3_front": ("color", "a_pose", 0.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "06_R3_side": ("color", "a_pose", 270.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "07_R3_back": ("color", "a_pose", 180.0, 0.0, (0, 0, 0.43), 1.0, 85),
    "08_R3_45degree": ("color", "a_pose", 40.0, 8.0, (0, 0, 0.43), None, 85),
    "09_R3_face_closeup": ("color", "hold", 10.0, 2.0, (0, -0.05, 0.665), None, 85),
    "10_R3_backpack_closeup": ("color", "a_pose", 155.0, 14.0, (0, 0.06, 0.44), None, 85),
    "12_R3_holding_weapon": ("color", "hold", 22.0, 8.0, (0, 0, 0.43), None, 85),
    "13_R3_running_pose": ("color", "run", 38.0, 8.0, (0, 0, 0.43), None, 85),
    "14_R3_shooting_pose": ("color", "shoot", 48.0, 8.0, (0, 0, 0.43), None, 85),
    "extra_R3_hold_back": ("color", "hold", 205.0, 10.0, (0, 0, 0.43), None, 85),
    "extra_R3_run_back": ("color", "run", 200.0, 14.0, (0, 0, 0.43), None, 85),
    "extra_R3_top_back": ("color", "run", 180.0, 32.0, (0, 0, 0.43), None, 85),
}
WEAPON_SHOTS = {"11_R3_weapon": (62.0, 12.0), "extra_R3_weapon_side": (90.0, 0.0)}
SCREEN = (1080, 2316)
GAME_FOV = 52.0
GAME_PITCH = 32.0


def fresh(samples: int, size, key: float = 1.0) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    studio.setup(samples=samples, size=size, key_strength=key)


def render_still(name: str, out: str, samples: int, size: int, face: str) -> None:
    mode, pose_name, azimuth, elevation, target, ortho, lens = STILLS[name]
    fresh(samples, (size, size))
    figure.build(poses.POSES[pose_name], mats.make(mode, face))
    close = {"09_R3_face_closeup": 1.15, "10_R3_backpack_closeup": 2.0}.get(name, 2.7)
    studio.camera(azimuth, elevation, target, ortho=ortho, lens=lens, distance=close)
    studio.render(os.path.join(out, f"{name}.png"))


def render_weapon(name: str, out: str, samples: int, size: int) -> None:
    fresh(samples, (size, size))
    place = Matrix.Translation((0.0, 0.04, 0.16)) @ Matrix.Diagonal((spec.GUN_SCALE,) * 3 + (1.0,))
    weapon.build(mats.make("color"), place)
    azimuth, elevation = WEAPON_SHOTS[name]
    studio.camera(azimuth, elevation, (0.0, -0.02, 0.15), lens=85, distance=1.0)
    studio.render(os.path.join(out, f"{name}.png"))


def hex_points(spacing: float, count: int) -> list[tuple[float, float]]:
    """The same slots as Formation.hex_points in the game (src/sim/formation.gd)."""
    reach = math.ceil(math.sqrt(count)) + 2
    row = spacing * math.sqrt(3.0) * 0.5
    points = [((i + 0.5 * (j % 2)) * spacing, j * row)
              for j in range(-reach, reach + 1) for i in range(-reach, reach + 1)]
    points.sort(key=lambda p: (round((p[0] ** 2 + p[1] ** 2) / 1e-6), p[1], p[0]))
    return points[:count]


def game_camera(rear: float, half_width: float):
    """BattleCamera.rest_for and pull_for (src/view/battle_camera.gd) for a 1080 x 2316 screen."""
    tan_x = math.tan(math.radians(GAME_FOV * 0.5))
    tan_y = tan_x * SCREEN[1] / SCREEN[0]
    pitch = math.radians(GAME_PITCH)
    # Godot axes: y up, z towards the viewer. Blender: z up, y towards the viewer.
    axis_z = Vector((0.0, math.cos(pitch), math.sin(pitch)))
    axis_y = Vector((0.0, -math.sin(pitch), math.cos(pitch)))
    depth = 5.8 / tan_x
    below = (0.81 * 2.0 - 1.0) * tan_y
    origin = axis_z * depth + axis_y * depth * below
    point = Vector((0.0, rear + 0.4, 0.0)) - origin
    local_y, local_depth = point.dot(axis_y), -point.dot(axis_z)
    need_down = -local_y / ((0.93 * 2.0 - 1.0) * tan_y) - local_depth
    need_side = (half_width + 0.4) / (0.92 * tan_x) - local_depth
    origin = origin + axis_z * max(need_down, need_side, 0.0)
    data = bpy.data.cameras.new("R3_GameCamera")
    data.sensor_fit = "HORIZONTAL"
    data.angle_x = math.radians(GAME_FOV)
    obj = bpy.data.objects.new("R3_GameCamera", data)
    obj.location = origin
    obj.rotation_euler = (-axis_z).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.scene.camera = obj
    return obj


def lane() -> None:
    """A plain road and verge in the prototype's colours, so only the soldiers are judged."""
    for name, half, colour, z in (("R3_Verge", 60.0, "#6FA066", -0.002), ("R3_Lane", 4.5, "#636B80", 0.0)):
        mesh = bpy.data.meshes.new(name)
        length = 80.0
        mesh.from_pydata([(-half, -length, z), (half, -length, z), (half, 20.0, z), (-half, 20.0, z)],
                         [], [(0, 1, 2, 3)])
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        node = material.node_tree.nodes["Principled BSDF"]
        node.inputs["Base Color"].default_value = spec.hex_to_linear(colour)
        node.inputs["Roughness"].default_value = 0.9
        mesh.materials.append(material)
        bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, mesh))


def render_army(name: str, count: int, out: str, samples: int, face: str, scale: float = 1.0,
                zoom: bool = True) -> None:
    """count soldiers on the game's formation slots, seen by the game camera."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    studio.setup(samples=samples, size=SCREEN, backdrop=False)
    scene = bpy.context.scene
    scene.render.film_transparent = False
    world = scene.world.node_tree.nodes["Background"]
    world.inputs["Color"].default_value = (0.55, 0.72, 0.95, 1.0)
    world.inputs["Strength"].default_value = 0.9
    for obj in [o for o in bpy.data.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(obj)
    sun = bpy.data.lights.new("R3_Sun", "SUN")
    sun.energy = 3.2
    sun.angle = math.radians(6.0)
    sun_obj = bpy.data.objects.new("R3_Sun", sun)
    sun_obj.rotation_euler = (math.radians(42.0), 0.0, math.radians(-35.0))
    scene.collection.objects.link(sun_obj)
    lane()
    materials = mats.make("color", face)
    slots = hex_points(0.42, count)
    variants = []
    for phase in (0.05, 0.30, 0.55, 0.80):
        objects = figure.build(poses.run(phase), materials)
        graph = bpy.context.evaluated_depsgraph_get()
        for obj in objects:
            # Apply the modifiers once so every copy shares one evaluated mesh.
            mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
            obj.modifiers.clear()
            obj.data = mesh
        variants.append(objects)
    for index, (x, y) in enumerate(slots):
        source = variants[(index * 7 + index // 3) % len(variants)]
        place = Matrix.Translation((x, y, 0.0)) @ Matrix.Diagonal((scale, scale, scale, 1.0))
        for obj in source:
            copy = bpy.data.objects.new(f"{obj.name}_{index}", obj.data)
            copy.matrix_world = place @ obj.matrix_world
            scene.collection.objects.link(copy)
    for objects in variants:
        for obj in objects:
            bpy.data.objects.remove(obj)
    rear = max(y for _, y in slots)
    half = max(abs(x) for x, _ in slots)
    game_camera(rear, half)
    path = os.path.join(out, f"{name}.png")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    if zoom:
        # The same camera at four times the resolution, cropped to the squad.
        factor = 4
        scene.render.resolution_x, scene.render.resolution_y = SCREEN[0] * factor, SCREEN[1] * factor
        scene.render.use_border = True
        scene.render.use_crop_to_border = True
        from bpy_extras.object_utils import world_to_camera_view

        front = min(y for _, y in slots)
        corners = [Vector((x, y, z)) for x in (-half - 0.5, half + 0.5)
                   for y in (front - 0.5, rear + 0.5) for z in (0.0, 0.95 * scale)]
        seen = [world_to_camera_view(scene, scene.camera, corner) for corner in corners]
        scene.render.border_min_x = max(min(p.x for p in seen), 0.0)
        scene.render.border_max_x = min(max(p.x for p in seen), 1.0)
        scene.render.border_min_y = max(min(p.y for p in seen), 0.0)
        scene.render.border_max_y = min(max(p.y for p in seen), 1.0)
        scene.render.filepath = os.path.join(out, f"{name}_zoom.png")
        bpy.ops.render.render(write_still=True)


def render_clip(clip: str, out: str, samples: int, face: str, size=(960, 960)) -> None:
    """Writes numbered frames for one video. The model is rebuilt for every frame of a cycle."""
    folder = os.path.join(out, "frames", clip)
    os.makedirs(folder, exist_ok=True)
    if clip == "turntable":
        frames = 120
        fresh(samples, size)
        figure.build(poses.HOLD, mats.make("color", face))
        for i in range(frames):
            for obj in [o for o in bpy.data.objects if o.type == "CAMERA"]:
                bpy.data.objects.remove(obj)
            studio.camera(360.0 * i / frames + 20.0, 8.0, (0, 0, 0.43), lens=85)
            studio.render(os.path.join(folder, f"{i:04d}.png"))
        return
    frames = 16 if clip == "run" else 14
    for i in range(frames):
        if clip == "run":
            pose = poses.run(i / frames)
        else:
            # A snap back in two frames, then an eased return.
            t = i / frames
            kick = 0.0 if t < 0.14 else (1.0 if t < 0.28 else max(1.0 - (t - 0.28) / 0.5, 0.0) ** 2)
            pose = poses.shoot(kick)
        fresh(samples, size)
        figure.build(pose, mats.make("color", face))
        studio.camera(38.0 if clip == "run" else 48.0, 8.0, (0, 0, 0.43), lens=85)
        studio.render(os.path.join(folder, f"{i:04d}.png"))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="build/art_r3")
    parser.add_argument("--only", default="")
    parser.add_argument("--samples", type=int, default=128)
    parser.add_argument("--size", type=int, default=1600)
    parser.add_argument("--clips", default="")
    parser.add_argument("--no-stills", action="store_true")
    args = parser.parse_args()
    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)
    face = os.path.join(out, "model", "r3_face_basecolor.png")
    if not os.path.exists(face):
        sys.exit("run tools/art/build_r3.py first: the face texture is missing")
    armies = {"17_R3_game_camera": (1, 1.0), "18_R3_army_10": (10, 1.0), "19_R3_army_30": (30, 1.0),
              "extra_R3_army_30_scale_085": (30, 0.85)}
    wanted = [n for n in args.only.split(",") if n]
    names = [] if args.no_stills else [*STILLS, *WEAPON_SHOTS, *armies]
    for name in names:
        if wanted and name not in wanted:
            continue
        start = time.time()
        if name in STILLS:
            render_still(name, out, args.samples, args.size, face)
        elif name in WEAPON_SHOTS:
            render_weapon(name, out, args.samples, args.size)
        else:
            render_army(name, armies[name][0], out, max(args.samples // 2, 16), face, armies[name][1])
        print(f"rendered {name} in {time.time() - start:.0f} s", flush=True)
    for clip in [c for c in args.clips.split(",") if c]:
        start = time.time()
        render_clip(clip, out, max(args.samples // 2, 16), face)
        print(f"rendered clip {clip} in {time.time() - start:.0f} s", flush=True)


if __name__ == "__main__":
    main()
