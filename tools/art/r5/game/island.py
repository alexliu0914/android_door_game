"""Builds the phone version of the approved island lane (army_env.build_b) for the Godot prototype.

  python island.py [--samples 256] [--out <models folder>]

Everything keeps the approved lane's own materials, lights and shapes, but with far fewer triangles.
Cycles bakes its light, soft shadows and occlusion into the vertex colours once, so the phone
draws the scenery unlit. Written files (models folder):
  infantry_r5_island.glb         SegNear, SegFar (one LENGTH of land, both sides), Isles, Bot, Boss, Gate
  infantry_r5_island_shore.png   how shallow the water is, one LENGTH by 48 m, for the water shader
  infantry_r5_island_noise.png   a small tiling noise for the water
  infantry_r5_island_clouds.png  the approved clouds, tiling sideways
  infantry_r5_island_stats.json  triangles, vertices and the lane's measures
Colours are stored as display colours (sRGB), which is what Godot's Compatibility renderer works in.
"""
from __future__ import annotations

import argparse
import json
import math
import random
import sys
from pathlib import Path

import bpy
import bmesh  # noqa: I001 - only importable once bpy is loaded
import numpy as np
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
sys.path[:0] = [str(HERE), str(HERE.parent)]

import army_env as env  # noqa: E402
import army_shapes as sh  # noqa: E402
import island_shapes as isl  # noqa: E402
from army_shapes import add, g  # noqa: E402
from island_shapes import LENGTH, SEA_Y  # noqa: E402

NAME = "infantry_r5_island"
SHORE_HALF = 24.0
SHORE_PIXELS = (96, 128)
CLOUD_SPAN, CLOUD_LOW, CLOUD_HIGH, CLOUD_DEPTH = 423.0, 14.0, 84.0, 342.0
CLOUD_PIXELS = (1024, 170)


# --- colour ----------------------------------------------------------------------------------
def neutral(rgb: np.ndarray) -> np.ndarray:
    """Khronos PBR Neutral, the view transform of the approved pictures."""
    start, desat = 0.8 - 0.04, 0.15
    low = rgb.min(axis=-1, keepdims=True)
    rgb = rgb - np.where(low < 0.08, low - 6.25 * low * low, 0.04)
    peak = rgb.max(axis=-1, keepdims=True)
    d = 1.0 - start
    new = 1.0 - d * d / (peak + d - start)
    k = 1.0 - 1.0 / (desat * (peak - new) + 1.0)
    rolled = rgb * new / np.maximum(peak, 1e-6)
    return np.where(peak < start, rgb, rolled * (1 - k) + new * k)


def encode(linear: np.ndarray) -> np.ndarray:
    c = np.clip(neutral(np.maximum(linear, 0.0)), 0.0, 1.0)
    return np.round(np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055) * 255) / 255


# --- scene -----------------------------------------------------------------------------------
def scene_objects() -> list:
    return [o for o in bpy.context.scene.objects if o.type in ("MESH", "FONT")]


def clear() -> None:
    for o in scene_objects():
        bpy.data.objects.remove(o, do_unlink=True)


def stage(samples: int) -> dict:
    """The approved lane's lights, world and materials; its light versions of robot and gate."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    cy = scene.cycles
    cy.device, cy.samples, cy.use_adaptive_sampling, cy.sample_clamp_indirect = "CPU", samples, False, 4.0
    cy.max_bounces, cy.diffuse_bounces, cy.glossy_bounces = 4, 2, 2
    cy.caustics_reflective = cy.caustics_refractive = False
    env.build_b()
    isles = [(o.data.name, o.matrix_world.copy()) for o in scene_objects() if o.name.split(".")[0] in ("Isle", "Arch")]
    clear()
    # The approved world shows its ambient light to diffuse rays only, which baking does not count as such.
    tree, new, link = env._world()
    ambient, out = new("ShaderNodeBackground"), new("ShaderNodeOutputWorld")
    ambient.inputs[0].default_value, ambient.inputs[1].default_value = sh.srgb("#DCE6F4"), 1.0
    link(ambient.outputs[0], out.inputs[0])
    data = bpy.data.cameras.new("Bake")
    data.sensor_fit, data.angle = "HORIZONTAL", math.radians(52)
    cam = bpy.data.objects.new("Bake", data)
    cam.matrix_world = Matrix.Translation(g(0, 11.7, 6.7)) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Rotation(math.radians(58), 4, "X")
    scene.collection.objects.link(cam)
    scene.camera = cam
    return {"isles": isles}


def m(name: str):
    return bpy.data.materials[name]


def ground_and_sea() -> list:
    """What the scenery stands on while it is baked: it bounces light and closes the shadows."""
    road = env._plane("CtxRoad", -4.55, 4.55, -LENGTH * 2.5, LENGTH * 1.5, 0.0, m("Asphalt"))
    sea = env._plane("CtxSea", -200, 200, -260, 60, SEA_Y, sh.mat("CtxSea", "#6C9FB2", rough=0.4))
    return [road, sea]


def join(name: str, objects: list):
    """One mesh in world space from many objects."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.data = o.data.copy()
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.name = obj.data.name = name
    return obj


def bake(obj) -> np.ndarray:
    """Lit, tone mapped, encoded colour of every face corner."""
    me = obj.data
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = layer
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bk = bpy.context.scene.render.bake
    bk.target, bk.view_from = "VERTEX_COLORS", "ACTIVE_CAMERA"
    bpy.ops.object.bake(type="COMBINED")
    out = np.empty(len(me.loops) * 4, np.float32)
    me.color_attributes["Col"].data.foreach_get("color", out)
    return out.reshape(-1, 4)[:, :3].astype(np.float64)


def smooth_corners(me, rgb: np.ndarray, seam: bool) -> np.ndarray:
    """Corners of smooth faces share one colour per vertex and material; flat faces keep one per corner.
    With `seam`, both ends of a repeating mesh get the same colours."""
    vert = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("vertex_index", vert)
    pos = np.array([v.co for v in me.vertices])
    keys = {}
    for p in me.polygons:
        if not p.use_smooth:
            continue
        for li in p.loop_indices:
            co = pos[vert[li]]
            z = round(-co[1], 3)  # Blender's Y is the game's z
            if seam and abs(z - LENGTH) < 0.01:
                z = 0.0
            keys.setdefault((p.material_index, round(co[0], 3), round(co[2], 3), z), []).append(li)
    out = rgb.copy()
    for loops in keys.values():
        out[loops] = rgb[loops].mean(axis=0)
    return out


def finish_colours(obj, rgb: np.ndarray) -> None:
    """Writes the final colours; alpha holds how firmly a vertex stands (1) or sways in the wind (0)."""
    me = obj.data
    vert = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("vertex_index", vert)
    sway = np.zeros(len(me.vertices), np.float32)
    if "sway" in me.attributes:
        me.attributes["sway"].data.foreach_get("value", sway)
        me.attributes.remove(me.attributes["sway"])
    alpha = np.round((1.0 - np.clip(sway, 0, 1)) * 255) / 255
    data = np.concatenate([encode(rgb), alpha[vert][:, None]], axis=1).astype(np.float32)
    me.color_attributes["Col"].data.foreach_set("color", data.ravel())
    plain = bpy.data.materials.get("island") or bpy.data.materials.new("island")
    me.materials.clear()
    me.materials.append(plain)
    me.polygons.foreach_set("material_index", [0] * len(me.polygons))
    for name in [u.name for u in me.uv_layers]:
        me.uv_layers.remove(me.uv_layers[name])


# --- one length of land ----------------------------------------------------------------------
CRATES = ((-5.75, -13.6, 0.12, 1.0), (5.8, -6.0, -0.2, 1.05), (5.8, -22.0, 0.15, 1.0))


def greenery(rnd, simple: bool) -> list:
    leafy = [m(f"Leaf{i}") for i in range(4)]
    dark = [m("Leaf3")] + leafy[:3]
    bushes = [isl.bush(i + 10, dark, simple) for i in range(4)]
    plants = [isl.plant(i, leafy, simple) for i in range(4)]
    out = []
    count = round(LENGTH / 0.95)
    for s in (-1, 1):
        for i in range(count):
            z = -LENGTH * (i + 0.5) / count + rnd.uniform(-0.3, 0.3)
            thick = isl.patches(z, s, 1.0)
            pick, yaw, size, x = rnd.randrange(4), rnd.uniform(0, 6.28), rnd.uniform(1.0, 1.35), s * rnd.uniform(5.55, 5.95)
            far = s * rnd.uniform(6.2, max(isl.shore(z, s) - 2.4, 6.3))
            blocked = any(x * cx > 0 and abs(z - cz) < 1.05 for cx, cz, _, _ in CRATES)
            if thick > -0.22 and not blocked:
                out.append(add("Bush", bushes[pick], (x, isl.land_height(x, z) - 0.08, z), yaw, size))
            if thick > (0.05 if not simple else 0.15):
                out.append(add("Plant", plants[pick], (far, isl.land_height(far, z), z), yaw, size))
    return out


def dressing(rnd, simple: bool) -> list:
    """Flowers, palms and crates: few and at chosen places, as in the approved picture."""
    leafy = [m(f"Leaf{i}") for i in range(4)]
    blossom = isl.flower([m("Petal"), m("Stamen")])
    bush = isl.bush(11, [m("Leaf3")] + leafy[:3], simple)
    out = []
    for s, zs in ((-1, (-5.5, -19.0, -36.0)), (1, (-12.0, -27.0, -40.5))):
        for z in zs:
            x = s * 5.95
            out.append(add("Bush", bush, (x, isl.land_height(x, z) - 0.08, z - 0.1), 0.7, 1.3))
            for k in range(3):
                at = (x + (k - 1) * 0.42, 0.88 + 0.10 * (k % 2), z + rnd.uniform(-0.35, 0.35))
                out.append(add("Flower", blossom, at, rnd.uniform(-0.5, 0.5), rnd.uniform(1.6, 1.9), (-0.8, rnd.uniform(-0.3, 0.3))))
    mats = [m("Trunk"), m("Coconut"), leafy[0], leafy[1]]
    palms = [isl.palm(i, mats, 4.4 + 0.5 * i, 0.8 + 0.25 * i, simple) for i in range(2)]
    for s, z, k, size in ((-1, -9.5, 0, 1.0), (1, -16.0, 1, 1.0), (-1, -29.0, 1, 1.05), (1, -36.5, 0, 1.1)):
        x = s * 6.7
        # The trunk leans towards the sea, so the crown never covers the lane.
        out.append(add("Palm", palms[k], (x, isl.land_height(x, z) - 0.05, z), math.pi if s > 0 else 0.0, size))
    box = isl.crate([m("CrateFrame"), m("CratePlank")], simple)
    for x, z, yaw, size in CRATES:
        out.append(add("Crate", box, (x, 0.05, z), yaw, size))
    return out


SEA_ROCKS = ((-1, -3.0, 4.4, 1.5), (-1, -24.0, 2.0, 1.9), (1, -13.0, 3.0, 2.0), (1, -33.0, 4.2, 1.6))


def rock_spots() -> list:
    """Families of three, as approved: (x, z, size, mesh, turn)."""
    rnd, out = random.Random(8), []
    for s, z, off, size in SEA_ROCKS:
        x = s * (isl.shore(z, s) + off)
        for k, (dx, dz, f) in enumerate(((0.0, 0.0, 1.0), (1.15, 0.55, 0.62), (-0.35, 1.1, 0.45))):
            out.append((x + s * dx * size, z + dz * size, size * f, (int(abs(z)) + k) % 5, rnd.uniform(0, 6.28)))
    return out


def segment(simple: bool):
    rnd = random.Random(5)
    out = [isl.terrain(m("Grass"), simple)]
    stones = (m("Stone"), m("Stone2"))
    step = 7.2 if simple else 2.4
    blocks = [isl.wall_block(step - 0.04, [stone]) for stone in stones]
    post = isl.pillar([m("StoneDark"), m("Stone"), m("PillarBand")], simple)
    for s in (-1, 1):
        for i in range(round(LENGTH / step)):
            out.append(add("Block", blocks[rnd.randrange(2)], (s * 4.72, 0, -step * (i + 0.5))))
        for i in range(6):
            # Half a pillar at each end would show the seam, so they stand inside the length.
            out.append(add("Pillar", post, (s * 4.82, 0, -7.2 * i - 3.6 if simple else -7.2 * i - 2.4)))
    out += greenery(rnd, simple) + dressing(rnd, simple)
    stones = [isl.decimated(bpy.data.meshes[f"Rock{i}"], 46 if simple else 140, f"RockLow{i}") for i in range(5)]
    for x, z, size, k, yaw in rock_spots():
        out.append(add("SeaRock", stones[k], (x, SEA_Y - 0.12 * size, z), yaw, size))
    obj = join("SegFar" if simple else "SegNear", out)
    ctx = ground_and_sea()
    for shift in (-LENGTH, LENGTH):
        copy = bpy.data.objects.new("CtxSeg", obj.data.copy())
        copy.location = g(0, 0, shift)
        bpy.context.scene.collection.objects.link(copy)
        ctx.append(copy)
    colours = smooth_corners(obj.data, bake(obj), True)
    return finalise(obj, colours, ctx)


def finalise(obj, colours: np.ndarray, context: list):
    finish_colours(obj, colours)
    for o in context:
        bpy.data.objects.remove(o, do_unlink=True)
    obj.hide_render = True
    print(f"{obj.name}: {triangles(obj)} triangles", flush=True)
    return obj


def triangles(obj) -> int:
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# --- things that do not scroll or that move on their own -------------------------------------
def isles(info: dict):
    """The headland and the far islands. The full rocks are baked and the light copy takes their colours,
    so the dark cracks stay although the shape has lost them."""
    def placed(meshes: dict) -> list:
        out = []
        for name, matrix in info["isles"]:
            o = bpy.data.objects.new("Isle", meshes[name])
            o.matrix_world = matrix
            bpy.context.scene.collection.objects.link(o)
            out.append(o)
        return out

    names = {n for n, _ in info["isles"]}
    low = {n: isl.decimated(bpy.data.meshes[n], 960, f"{n}Low") for n in names}
    full = join("IslesFull", placed({n: bpy.data.meshes[n] for n in names}))
    ctx = ground_and_sea()
    rgb = smooth_corners(full.data, bake(full), False)
    vert = np.empty(len(full.data.loops), np.int64)
    full.data.loops.foreach_get("vertex_index", vert)
    colour = np.zeros((len(full.data.vertices), 3))
    colour[vert] = rgb
    tree = KDTree(len(colour))
    for v in full.data.vertices:
        tree.insert(v.co, v.index)
    tree.balance()
    bpy.data.objects.remove(full, do_unlink=True)
    obj = join("Isles", placed(low))
    me = obj.data
    # Nobody sees what is under water or behind.
    bm = bmesh.new()
    bm.from_mesh(me)
    hidden = [f for f in bm.faces if max(v.co.z for v in f.verts) < SEA_Y - 0.1 or f.normal.y < -0.55]
    bmesh.ops.delete(bm, geom=hidden, context="FACES")
    bm.to_mesh(me)
    bm.free()
    near = np.array([np.mean([colour[i] for _, i, _ in tree.find_n(v.co, 5)], axis=0) for v in me.vertices])
    for old in list(me.color_attributes):
        me.color_attributes.remove(old)
    me.color_attributes.active_color = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    vert = np.empty(len(me.loops), np.int64)
    me.loops.foreach_get("vertex_index", vert)
    return finalise(obj, near[vert], ctx)


def robot(name: str, factor: float, faces: int):
    """The approved toy robot, 1 m tall, facing the camera (+z), baked on the road."""
    old = isl.coarse(factor, True)
    mesh = sh.robot([m("BotRed"), m("BotDark"), m("BotCream"), m("BotEye"), m("BotSteel")])
    isl.restore(old)
    for p in mesh.polygons:
        p.use_smooth = True
    # The face and the cream belly plate stay round; feet and arms carry the loss.
    mesh = isl.decimated(mesh, faces, name, lambda co: abs(co.x) < 0.24 and co.y < -0.1 and co.z > 0.27)
    # In place on the road with the camera's own view, so its painted highlights fall right.
    obj = join(name, [add(name, mesh, (0, 0, -20), math.pi, 1.3)])
    ctx = ground_and_sea()
    colours = smooth_corners(obj.data, bake(obj), False)
    obj.data.transform(Matrix.Diagonal((1 / 1.3, 1 / 1.3, 1 / 1.3, 1)) @ Matrix.Translation(-g(0, 0, -20)))
    return finalise(obj, colours, ctx)


def gate():
    """The three posts of a gate; the panels are drawn by Godot."""
    old = isl.coarse(0.4)
    old_z, env.GATE_Z = env.GATE_Z, -20.0
    env._gate_posts()
    env.GATE_Z = old_z
    isl.restore(old)
    obj = join("Gate", [o for o in scene_objects() if o.name.split(".")[0] == "Post"])
    ctx = ground_and_sea()
    colours = smooth_corners(obj.data, bake(obj), False)
    obj.data.transform(Matrix.Translation(-g(0, 0, -20)))
    return finalise(obj, colours, ctx)


# --- textures --------------------------------------------------------------------------------
def save_png(path: Path, pixels: np.ndarray, mode: str) -> None:
    from PIL import Image

    Image.fromarray(np.clip(np.round(pixels * 255), 0, 255).astype(np.uint8), mode).save(path, optimize=True)


def shore_map(path: Path) -> None:
    """Red: 0 at the waterline, 1 in open water. Rows run up the lane (z = 0 at the top row)."""
    w, h = SHORE_PIXELS
    spots = rock_spots()
    img = np.ones((h, w))
    for r in range(h):
        z = -LENGTH * (r + 0.5) / h
        for c in range(w):
            x = ((c + 0.5) / w * 2 - 1) * SHORE_HALF
            if abs(x) < 16:
                img[r, c] = min(max(SEA_Y - isl.land_height(x, z), 0.0), 1.4) / 1.4
            for rx, rz, size, _, _ in spots:
                dz = (z - rz + LENGTH / 2) % LENGTH - LENGTH / 2
                d = max(math.hypot(x - rx, dz) - size * 0.92, 0.0)
                img[r, c] = min(img[r, c], 0.34 + d / 1.8)
    save_png(path, img, "L")


def noise_map(path: Path, size: int = 128) -> None:
    """Red: soft round swells. Green: finer ripples stretched sideways. Both tile."""
    rng = np.random.default_rng(5)
    fx, fy = np.meshgrid(np.fft.fftfreq(size) * size, np.fft.fftfreq(size) * size)

    def band(low: float, high: float, stretch: float) -> np.ndarray:
        f = np.hypot(fx * stretch, fy)
        spectrum = np.fft.fft2(rng.standard_normal((size, size))) * np.exp(-((f - (low + high) / 2) / (high - low)) ** 2)
        spectrum[0, 0] = 0
        v = np.fft.ifft2(spectrum).real
        return 0.5 + 0.5 * np.clip(v / (2.6 * v.std()), -1, 1)

    save_png(path, np.stack([band(3, 9, 1.0), band(8, 22, 1.9), np.zeros((size, size))], axis=-1), "RGB")


def clouds(path: Path) -> None:
    """The approved clouds painted once, as a strip that repeats sideways."""
    from PIL import Image

    rnd = random.Random(5)
    made = []
    for c in range(9):
        bm = bmesh.new()
        for i in range(8):
            a = (i - 3.5) / 3.5
            sh.ball(bm, (a * 13, rnd.uniform(-2, 2), rnd.uniform(0, 2.2) + 3.2 * (1 - a * a)), 5.6 * (1.15 - a * a * 0.7) * rnd.uniform(0.8, 1.1), 0, 24)
        mesh = sh.finish("Cloud", bm, [m("Cloud")])
        x, y, size = -CLOUD_SPAN / 2 + 47 * (c + 0.5) + rnd.uniform(-8, 8), 30 + rnd.uniform(0, 34), rnd.uniform(0.7, 1.2)
        made += [add("Cloud", mesh, (x + shift, y, -330), 0.0, size) for shift in (-CLOUD_SPAN, 0, CLOUD_SPAN)]
    scene, r = bpy.context.scene, bpy.context.scene.render
    data = bpy.data.cameras.new("Sky")
    data.type, data.ortho_scale, data.clip_end = "ORTHO", CLOUD_SPAN, 2000
    cam = bpy.data.objects.new("Sky", data)
    cam.matrix_world = Matrix.Translation(g(0, (CLOUD_LOW + CLOUD_HIGH) / 2, 0)) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "X")
    scene.collection.objects.link(cam)
    old, scene.camera = scene.camera, cam
    r.resolution_x, r.resolution_y, r.resolution_percentage, r.film_transparent = *CLOUD_PIXELS, 100, True
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGBA"
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    scene.camera = old
    for o in made:
        bpy.data.objects.remove(o, do_unlink=True)
    # Clear pixels are white, not black, or the filter would draw dark rims.
    px = np.asarray(Image.open(path).convert("RGBA")).astype(float) / 255
    px[..., :3] = np.where(px[..., 3:] > 0, px[..., :3], 1.0)
    save_png(path, px, "RGBA")


# --- files -----------------------------------------------------------------------------------
def export(objects: list, path: Path) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        # The exporter's axes face the other way than the game's.
        o.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
        o.hide_render = False
        o.select_set(True)
    wanted = dict(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_normals=False,
                  export_texcoords=False, export_tangents=False, export_materials="EXPORT", export_vertex_color="ACTIVE",
                  export_all_vertex_colors=False, export_animations=False, export_skins=False, export_morph=False, export_extras=False)
    known = set(bpy.ops.export_scene.gltf.get_rna_type().properties.keys())
    bpy.ops.export_scene.gltf(**{k: v for k, v in wanted.items() if k in known})


def triangles_in(path: Path) -> dict:
    """Counted in the written file: the exporter drops slivers."""
    raw = path.read_bytes()
    doc = json.loads(raw[20:20 + int.from_bytes(raw[12:16], "little")])
    out = {}
    for node in doc["nodes"]:
        parts = doc["meshes"][node["mesh"]]["primitives"]
        out[node["name"]] = {"triangles": sum(doc["accessors"][p["indices"]]["count"] // 3 for p in parts)}
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=256)
    ap.add_argument("--out", type=Path, default=REPO / "prototypes/infantry/r5/models")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    env._shore, env._land_height = isl.shore, isl.land_height
    info = stage(args.samples)
    clouds(args.out / f"{NAME}_clouds.png")
    shore_map(args.out / f"{NAME}_shore.png")
    noise_map(args.out / f"{NAME}_noise.png")
    made = [segment(False), segment(True), isles(info), robot("Bot", 0.32, 400), robot("Boss", 0.55, 1350), gate()]
    stats = {
        "length": LENGTH, "sea_y": SEA_Y, "shore_half": SHORE_HALF,
        "clouds": {"span": CLOUD_SPAN, "low": CLOUD_LOW, "high": CLOUD_HIGH, "depth": CLOUD_DEPTH},
    }
    export(made, args.out / f"{NAME}.glb")
    stats["meshes"] = triangles_in(args.out / f"{NAME}.glb")
    (args.out / f"{NAME}_stats.json").write_text(json.dumps(stats, indent=1) + "\n")


if __name__ == "__main__":
    main()
