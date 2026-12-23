"""Cycles studio for the R3 renders: a seamless backdrop, three area lights and a camera."""

from __future__ import annotations

import math

import bpy
from mathutils import Vector

from . import spec

BACKDROP = "#E7DFD8"


def setup(samples: int = 96, size: tuple[int, int] = (1600, 1600), backdrop: bool = True,
          key_strength: float = 1.0, lighting: str = "A") -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    # Scene sync dominates; keeping it makes every further view about 15 times faster.
    scene.render.use_persistent_data = True
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = scene.world or bpy.data.worlds.new("R3_World")
    scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = (0.80, 0.82, 0.88, 1.0)
    background.inputs["Strength"].default_value = 0.75
    if backdrop:
        _backdrop()
    if lighting == "R5":
        # Full-figure light matched to the turnaround: a weak even sky, so the blues keep their
        # depth, and large soft lamps that put broad highlights on the helmet and boots.
        background.inputs["Color"].default_value = (0.90, 0.88, 0.88, 1.0)
        background.inputs["Strength"].default_value = 0.42
        _light("R5_Key", (-1.5, -2.4, 2.5), 62.0, 1.5, (1.0, 0.975, 0.94))
        _light("R5_Fill", (2.3, -1.9, 1.5), 34.0, 1.9, (0.96, 0.97, 1.0))
        _light("R5_Face", (0.0, -3.0, 0.6), 21.0, 1.8, (1.0, 0.97, 0.93))
        _light("R5_BackL", (1.7, 2.3, 2.1), 40.0, 1.5, (1.0, 0.98, 0.95))
        _light("R5_BackR", (-1.8, 2.3, 1.9), 34.0, 1.7, (0.97, 0.98, 1.0))
        # The floor only sees one large lamp overhead: a compact contact shadow like the turnaround's.
        _light("R5_Floor", (-0.3, -0.4, 2.8), 40.0, 3.0, (1.0, 1.0, 1.0))
        # Mirrored by the glossy helmet, these two lamps show as a second pair of discs beside the key's.
        for name in ("R5_Fill", "R5_BackR"):
            bpy.data.objects[name].visible_glossy = False
        _spare_floor(("R5_Key", "R5_Fill", "R5_Face", "R5_BackL", "R5_BackR"), "R5_Floor")
        return
    if lighting == "B":
        # Display-case light: very large soft sources all round, a warm key and two gentle rims.
        background.inputs["Color"].default_value = (0.86, 0.86, 0.90, 1.0)
        background.inputs["Strength"].default_value = 0.95
        _light("R4B_Key", (-1.3, -2.4, 2.0), 30.0, 3.4, (1.0, 0.96, 0.90))
        _light("R4B_Fill", (2.3, -1.9, 1.0), 15.0, 3.6, (0.93, 0.96, 1.0))
        _light("R4B_Top", (0.0, -0.3, 3.2), 16.0, 3.0, (1.0, 1.0, 1.0))
        _light("R4B_Face", (0.0, -3.0, 0.55), 8.0, 2.2, (1.0, 0.97, 0.93))
        _light("R4B_RimL", (-1.9, 1.9, 1.7), 20.0, 1.6, (1.0, 0.97, 0.93))
        _light("R4B_RimR", (1.9, 1.9, 1.7), 18.0, 1.6, (0.95, 0.97, 1.0))
        return
    _light("R3_Key", (-1.5, -2.2, 2.6), 46.0 * key_strength, 1.6, (1.0, 0.97, 0.92))
    _light("R3_Fill", (2.2, -1.6, 1.2), 16.0 * key_strength, 2.4, (0.90, 0.94, 1.0))
    # A low front light, so the face under the brim is not left in shadow.
    _light("R3_Face", (0.0, -3.0, 0.75), 12.0 * key_strength, 1.4, (1.0, 0.97, 0.93))
    _light("R3_Rim", (0.6, 2.4, 2.2), 30.0 * key_strength, 1.2, (1.0, 0.98, 0.95))


def _spare_floor(lamps: tuple, own: str) -> None:
    """Lamps skip the floor and `own` lights nothing else: long lamp shadows greyed the whole frame."""
    floor = bpy.data.objects.get("R3_Backdrop")
    if floor is None:
        bpy.data.objects.remove(bpy.data.objects[own], do_unlink=True)
        return
    for state, names in (("EXCLUDE", lamps), ("INCLUDE", (own,))):
        group = bpy.data.collections.new(f"R5_Floor_{state}")
        group.objects.link(floor)
        group.collection_objects[0].light_linking.link_state = state
        for lamp in names:
            bpy.data.objects[lamp].light_linking.receiver_collection = group


def _light(name: str, position, power: float, size: float, colour) -> None:
    data = bpy.data.lights.new(name, "AREA")
    if name.startswith("R5_"):
        data.shape = "DISK"  # square lamps drew two pale squares on the helmet
    data.energy = power
    data.size = size
    data.color = colour
    obj = bpy.data.objects.new(name, data)
    obj.location = position
    aim = Vector((0.0, 0.0, 0.42)) - Vector(position)
    obj.rotation_euler = aim.to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)


def _backdrop() -> None:
    mesh = bpy.data.meshes.new("R3_Backdrop")
    r = 12.0
    mesh.from_pydata([(-r, -r, 0), (r, -r, 0), (r, r, 0), (-r, r, 0)], [], [(0, 1, 2, 3)])
    material = bpy.data.materials.new("R3_BackdropMat")
    material.use_nodes = True
    node = material.node_tree.nodes["Principled BSDF"]
    node.inputs["Base Color"].default_value = spec.hex_to_linear(BACKDROP)
    node.inputs["Roughness"].default_value = 0.9
    mesh.materials.append(material)
    obj = bpy.data.objects.new("R3_Backdrop", mesh)
    # Only the shadow is kept; render() lays the frame over a flat backdrop colour.
    obj.is_shadow_catcher = True
    bpy.context.scene.collection.objects.link(obj)


def camera(azimuth: float, elevation: float = 4.0, target=(0.0, 0.0, 0.43), distance: float = 2.7,
           ortho: float | None = None, lens: float = 85.0, name: str = "R3_Camera"):
    """azimuth 0 looks at the front, 90 at the character's left side, 180 at the back, 270 at the
    right side (facing right in the picture, as the reference side view does)."""
    data = bpy.data.cameras.new(name)
    if ortho:
        data.type = "ORTHO"
        data.ortho_scale = ortho
    else:
        data.lens = lens
    obj = bpy.data.objects.new(name, data)
    a, e = math.radians(azimuth), math.radians(elevation)
    target = Vector(target)
    offset = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    # A longer lens stands further back, so every lens frames about the same height.
    obj.location = target + offset * (4.2 if ortho else distance * lens / 85.0)
    obj.rotation_euler = (-offset).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.scene.camera = obj
    return obj


def render(path: str, colour: str = BACKDROP) -> None:
    """Renders with a transparent film and lays the result over the backdrop colour."""
    from PIL import Image

    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    frame = Image.open(path).convert("RGBA")
    flat = Image.new("RGBA", frame.size, colour)
    Image.alpha_composite(flat, frame).convert("RGB").save(path)
