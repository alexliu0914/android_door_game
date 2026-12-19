"""Renders the front, side and back views of one infantry model with Cycles (P4-A6.0).

    python tools/art/render_preview.py [--quality standard] [--out build/art_preview] [--samples 64]

Writes 01_infantry_front.png, 02_infantry_side.png and 03_infantry_back.png. These are Blender
renders for judging the shape; how the model looks in the game is judged from the Godot captures.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import export_glb  # noqa: E402
import infantry_parts as parts  # noqa: E402

# Camera positions in Blender space, where the soldier faces +Y.
VIEWS = {
    "01_infantry_front": Vector((0.0, 4.0, 0.0)),
    "02_infantry_side": Vector((4.0, 0.0, 0.0)),
    "03_infantry_back": Vector((0.0, -4.0, 0.0)),
}
BACKDROP = (0.6, 0.6, 0.62, 1.0)


def _light(name: str, energy: float, rotation: tuple) -> None:
    data = bpy.data.lights.new(name, "SUN")
    data.energy = energy
    data.angle = 0.35
    obj = bpy.data.objects.new(name, data)
    obj.rotation_euler = rotation
    bpy.context.scene.collection.objects.link(obj)


def _setup(samples: int, size: int) -> bpy.types.Object:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = size
    scene.render.resolution_y = size
    scene.render.film_transparent = False
    # Standard keeps the palette as authored; the default tone mapping washes the blues out.
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("backdrop")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = BACKDROP
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    scene.world = world
    cam_data = bpy.data.cameras.new("camera")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.15
    camera = bpy.data.objects.new("camera", cam_data)
    scene.collection.objects.link(camera)
    scene.camera = camera
    return camera


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--quality", default="standard", choices=sorted(parts.QUALITIES))
    parser.add_argument("--out", default="build/art_preview")
    parser.add_argument("--samples", type=int, default=64)
    parser.add_argument("--size", type=int, default=1024)
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    camera = _setup(args.samples, args.size)
    export_glb.to_object(parts.build_soldier(parts.QUALITIES[args.quality]), "infantry")
    target = Vector((0.0, 0.0, 0.45))
    for name, offset in VIEWS.items():
        for obj in [o for o in bpy.data.objects if o.type == "LIGHT"]:
            bpy.data.objects.remove(obj)
        camera.location = target + offset
        camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
        # The key light comes from over the camera's left shoulder in every view.
        yaw = camera.rotation_euler.z
        _light("key", 2.4, (0.9, 0.0, yaw - 0.6))
        _light("fill", 0.6, (1.2, 0.0, yaw + 1.2))
        bpy.context.scene.render.filepath = str(out / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"wrote {out / name}.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
