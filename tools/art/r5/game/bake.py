"""Bakes the high-poly soldier's real materials onto a low-poly one: base colour, normal, occlusion, roughness, metallic.

  maps = bake.run(low, soldier)            low from lowpoly.build(), soldier from weights.bind_soldier(), both in the scene
  bake_maps.save(maps, folder, name, 1024) infantry_r5_<lod>_base.png, _normal.png, _orm.png

Cycles evaluates the high-poly's own node chains, face texture and point attributes at every texel. Each part of the soldier is
baked alone, so a glove never picks up the gun it holds, and is shaded among a few neighbours only (SHADES), so the occlusion
holds in every pose. The bake runs at SIZE, several samples per texel of the shipped size: weave, stitches and finger lines
are finer than a texel and would break up into noise otherwise.
"""

from __future__ import annotations

import math
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

from parts5.suit_pocket import FACING

from . import weights
from .lowpoly_finish import islands
from .lowpoly_fit import PARTS, bake_from

SIZE = 4096
# How far above and below the low-poly surface the high-poly one is looked for, in metres. Bent fingers lie close together; the
# thigh pockets and the pouches stand off further than anything else, and a ray that starts inside one bakes its dark lining.
REACH = {"suit": 0.042, "pack": 0.036, "collar": 0.035, "button": 0.008, "cape": 0.024, "face": 0.020,
         "palm": 0.009, "fist": 0.009, "glove_R": 0.009, "gun": 0.010,
         "sole_L": 0.012, "sole_R": 0.012}
REACH_ELSE = 0.014
# How squarely a ray has to meet a face, as the cosine between both. The pouches' backs, seen edge-on past their rim, are the
# pack's dark side; they would smear over the whole edge of its box. The collar's rolled rim glittered for the same reason.
SQUARE = {"pack": 0.44, "collar": 0.60}
SQUARE_ELSE = 0.20
GLOVES = ("palm", "fist", "glove_R")  # the grooves are in their colour already, so they take only half the occlusion
# Which parts darken a part. Arms, gloves and gun move against the body, so none of them leaves its shadow on it; the
# uniform's sleeves are one mesh with it and hang free in the bind pose.
HEAD = ("helmet", "ear_L", "ear_R", "face", "collar")
SHADES = {
    "button": ("button",),
    **{part: HEAD for part in HEAD}, "cape": ("cape", "collar", "suit", "pack"), "suit": ("suit", "pack", "cape", "collar"),
    "pack": ("pack", "cape"), "sleeve_L": ("suit", "cape", "glovecuff_L"), "sleeve_R": ("suit", "cape", "glovecuff_R"),
    "palm": ("palm",), "fist": ("fist",), "glove_R": ("glove_R",), "gun": ("gun",),
    **{f"glovecuff_{t}": (f"glovecuff_{t}", "suit") for t in "LR"},
    **{f"{n}_{t}": (f"cuff_{t}", f"boot_{t}", f"sole_{t}", "suit") for n in ("cuff", "boot", "sole") for t in "LR"},
}
AO_REACH = 0.045  # metres; contact shade only, the open shade belongs to the game's light
ORIGIN = "bake_origin"
STEEP = 0.35  # the most a glove's normal map leans, as the sine of the angle
SINK = 0.008  # metres the thigh pockets are pushed in for the bake
SLEEVE = 0.5  # place on the arm's chain from which on the uniform counts as sleeve
# A ray that starts inside a neighbouring strap or finger sees that one from within. Those texels are baked again from other
# distances, as shares of the reach, and take the first one that sees an outer face.
TRIES = (1.0, 0.45)
PASSES = ("base", "surface", "shade", "normal")


def seen_by(part: str, names: list) -> list:
    """The high-poly objects whose surface lands on a part. The helmet's low-poly edge also shows a strip of the lining."""
    return bake_from(part, names) + [n for n in names if part == "helmet" and n.startswith("R5_HelmetLining")]


class Paint:
    """Copies of the high-poly materials with one more output per pass: every value comes from the original node chain."""

    def __init__(self, soldier: list) -> None:
        self.ways: list = []
        self.copies = {m: m.copy() for m in {slot.material for obj in soldier for slot in obj.material_slots}}
        for material in self.copies.values():
            tree = material.node_tree
            out = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output)
            shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
            occlusion = tree.nodes.new("ShaderNodeAmbientOcclusion")
            occlusion.samples = 16
            occlusion.inputs["Distance"].default_value = AO_REACH
            pack = tree.nodes.new("ShaderNodeCombineColor")
            self._feed(tree, shader.inputs["Roughness"], pack.inputs[0])
            if shader.inputs["Specular IOR Level"].default_value == 0.0:  # the eyes: their highlights are painted, they reflect nothing
                for link in list(pack.inputs[0].links):
                    tree.links.remove(link)
                pack.inputs[0].default_value = 1.0
            self._feed(tree, shader.inputs["Metallic"], pack.inputs[1])
            for node in [n for n in tree.nodes if n.type == "TEX_COORD"]:
                place = tree.nodes.new("ShaderNodeAttribute")
                place.attribute_name = ORIGIN
                for link in list(node.outputs["Object"].links):
                    tree.links.new(place.outputs["Vector"], link.to_socket)
            glow = {}
            for name in ("base", "surface", "shade"):
                glow[name] = tree.nodes.new("ShaderNodeEmission")
            self._feed(tree, shader.inputs["Base Color"], glow["base"].inputs["Color"])
            tree.links.new(pack.outputs[0], glow["surface"].inputs["Color"])
            tree.links.new(occlusion.outputs["AO"], glow["shade"].inputs["Color"])
            self.ways.append((tree, out.inputs["Surface"], {k: n.outputs[0] for k, n in glow.items()} | {"normal": shader.outputs[0]}))

    @staticmethod
    def _feed(tree, source, target) -> None:
        if source.is_linked:
            tree.links.new(source.links[0].from_socket, target)
        elif target.type == "RGBA":
            target.default_value = tuple(source.default_value)
        else:
            target.default_value = source.default_value

    def use(self, name: str) -> None:
        for tree, socket, ways in self.ways:
            tree.links.new(ways[name], socket)


class Stage:
    """Every part a bake of its own, but all in one go: each one is set down with its high-poly objects and its neighbours
    in a place of its own, out of reach of the others. The rays' target is a single mesh, because Blender starts the
    renderer anew for every object they may meet; the materials then read the place in their old object from ORIGIN."""

    APART = 2.0

    def __init__(self, low, soldier: list, materials: dict) -> None:
        graph, self.materials = bpy.context.evaluated_depsgraph_get(), materials
        self.frozen = {obj.name: (bpy.data.meshes.new_from_object(obj.evaluated_get(graph)), obj.matrix_world.copy()) for obj in soldier}
        sources = []  # what the rays may meet
        self.shades: list = []  # what only darkens
        for index, part in enumerate(PARTS):
            place = Matrix.Translation(self._place(index))
            own = seen_by(part, list(self.frozen))
            near = {name for other in SHADES[part] for name in bake_from(other, list(self.frozen))}
            sources += [self._put(name, place, part, True) for name in own]
            self.shades += [self._put(name, place, part) for name in sorted(near - set(own))]
        bpy.ops.object.select_all(action="DESELECT")
        for obj in sources:
            obj.select_set(True)
        self.source = bpy.context.view_layer.objects.active = sources[0]
        bpy.ops.object.join()
        for layer in self.source.data.uv_layers:  # only the eyes have one
            layer.active_render = True
        self._low(low)

    def _place(self, index: int) -> tuple:
        return (index % 5 * self.APART, index // 5 * self.APART, 0.0)

    def _put(self, name: str, place, part: str, own: bool = False):
        mesh, matrix = self.frozen[name]
        if own:
            mesh = mesh.copy()
            if part == "suit":
                lay_flat(mesh, name)
            if part == "suit" and name.startswith("R5_Suit"):
                cut_sleeves(mesh)
            for slot, material in enumerate(mesh.materials):
                mesh.materials[slot] = self.materials[material]
            co = np.empty(len(mesh.vertices) * 3, np.float32)
            mesh.vertices.foreach_get("co", co)
            mesh.attributes.new(ORIGIN, "FLOAT_VECTOR", "POINT").data.foreach_set("vector", co)
        obj = bpy.data.objects.new("stage", mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.matrix_world = place @ matrix
        return obj

    def _low(self, low) -> None:
        """The low-poly with its parts set apart, and the cage the rays start from: each part blown up by its reach along
        normals that ignore hard edges, so the rays of two faces leave no gap between them."""
        self.low, self.cage = (bpy.data.objects.new(name, low.data.copy()) for name in ("stage_low", "stage_cage"))
        mesh, count = self.low.data, len(low.data.vertices)
        ids, corners = np.empty(len(mesh.polygons), np.int32), np.empty(len(mesh.loops), np.int32)
        mesh.attributes["part_id"].data.foreach_get("value", ids)
        mesh.loops.foreach_get("vertex_index", corners)
        part = np.zeros(count, int)
        part[corners] = np.repeat(ids, 3)
        co, normal = np.empty(count * 3), np.empty(count * 3)
        mesh.vertices.foreach_get("co", co)
        mesh.vertices.foreach_get("normal", normal)
        co = co.reshape(-1, 3) + np.array([self._place(i) for i in range(len(PARTS))])[part]
        self._reach = np.array([REACH.get(name, REACH_ELSE) for name in PARTS])[part][:, None] * normal.reshape(-1, 3)
        self._co = co
        for obj in (self.low, self.cage):
            bpy.context.scene.collection.objects.link(obj)
            for ray in ("camera", "diffuse", "glossy", "transmission", "volume_scatter", "shadow"):  # or it would shade what lies below it
                setattr(obj, f"visible_{ray}", False)
        self.low.data.vertices.foreach_set("co", co.ravel())
        self.low.data.update()

    def start(self, share: float) -> None:
        """Puts the cage at that share of the full reach."""
        self.cage.data.vertices.foreach_set("co", (self._co + self._reach * share).ravel())
        self.cage.data.update()

    def clear(self) -> None:
        for obj in (*self.shades, self.source, self.low, self.cage):
            bpy.data.objects.remove(obj)
        for mesh in [m for m in bpy.data.meshes if m.users == 0]:
            bpy.data.meshes.remove(mesh)


def lay_flat(mesh, name: str) -> None:
    """Sinks the thigh pockets into the cloth, down to the height the low-poly thigh has there. At their full height the rays
    of two neighbouring triangles met a pocket's edge in different places, and it came out as a saw."""
    if not name.startswith(("R5_Pocket", "R5_SuitStitches")):
        return
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    if name.startswith("R5_Suit"):  # stitches on a pocket's edge are smaller than a texel and only fray it
        remove(mesh, weights.on_pocket(co))
        return
    way = np.array([math.sin(FACING), -math.cos(FACING), 0.0]) * SINK
    co -= way * np.c_[np.sign(co[:, 0]), np.ones((len(co), 2))]
    mesh.vertices.foreach_set("co", co.ravel())
    mesh.update()


def cut_sleeves(mesh) -> None:
    """The hanging sleeves lie so close to the trunk that rays towards the chest strap started inside them and tore it."""
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    near = np.where((np.abs(co[:, 0]) > 0.080) & (co[:, 2] > 0.30))[0]
    sleeve = np.zeros(len(co), bool)
    sleeve[near] = weights.uniform().places(co[near])[1] > SLEEVE
    remove(mesh, sleeve)


def remove(mesh, points: np.ndarray) -> None:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.verts[int(i)] for i in np.where(points)[0]], context="VERTS")
    bm.to_mesh(mesh)
    bm.free()


def _target(size: int, name: str):
    """A material whose image receives the bake."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    node = material.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = bpy.data.images.new(name, size, size, alpha=True, float_buffer=True)
    node.image.colorspace_settings.name = "Non-Color"
    material.node_tree.nodes.active = node
    return material, node.image


def _engine() -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 1
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = False
    scene.render.bake.use_pass_direct = scene.render.bake.use_pass_indirect = False


def run(low, soldier: list, size: int = SIZE) -> dict:
    """Pass -> (size, size, 3) array of raw values, first row at the bottom of the atlas, and "hit", a mask of the texels that
    saw the high-poly model from outside."""
    _engine()
    paint, others, raw = Paint(soldier), {obj: obj.hide_render for obj in bpy.data.objects}, {}
    stage, triangle = Stage(low, soldier, paint.copies), triangles_of(low, size)
    wanted = triangle >= 0
    part = np.empty(len(low.data.polygons), np.int32)
    low.data.attributes["part_id"].data.foreach_get("value", part)
    square = np.array([SQUARE.get(name, SQUARE_ELSE) for name in PARTS], np.float32)[part][triangle]
    for obj in others:
        obj.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (stage.source, stage.low):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = stage.low
    stage.cage.hide_render = True
    raw["hit"] = np.zeros((size, size), bool)
    for share in TRIES:
        started, new = time.time(), {}
        stage.start(share)
        for name in PASSES:
            paint.use(name)
            for obj in stage.shades:
                obj.hide_render = name != "shade"
            new[name] = _bake(stage, name, size)
        # Nothing was met where the roughness is 0; a normal that points into the surface is a face seen from within.
        good = (new["surface"][..., 0] > 0.0) & (new["normal"][..., 2] * 2.0 - 1.0 > square) & ~raw["hit"]
        good &= ~sealed(new["shade"][..., 0], good)
        for name in PASSES:
            raw.setdefault(name, np.zeros((size, size, 3), np.float32))[good] = new[name][good]
        raw["hit"] |= good
        left = int((wanted & ~raw["hit"]).sum())
        print(f"baked from {share:.2f} of the reach in {time.time() - started:.0f} s, {left / wanted.sum():.1%} of the texels still empty",
              flush=True)
    fist = raw["base"][pick := wanted & (part[triangle] == PARTS.index("fist"))]
    raw["base"][pick] = np.maximum(fist, np.median(fist, 0) * 0.86)  # the shade between the curled fingers
    soft = np.array([name in GLOVES for name in PARTS])[part][triangle] & wanted
    raw["shade"][soft] = 0.5 + 0.5 * raw["shade"][soft]
    _calm(raw, np.where(wanted, part[triangle], -1))
    _plain(raw, np.where(wanted, _islands(low)[triangle], -1))
    stage.clear()
    for obj, state in others.items():
        obj.hide_render = state
    for material in paint.copies.values():
        bpy.data.materials.remove(material)
    return raw


def _calm(raw: dict, part: np.ndarray) -> None:
    """The low-poly gloves cut straight through the finger folds, and the collar through its rolled rim. What the rays read
    there points anywhere, so its slope is limited on the gloves and left out on the collar, which glittered under the chin."""
    for name, most in (*((g, STEEP) for g in GLOVES), ("collar", 0.0)):
        pick = part == PARTS.index(name)
        slope = raw["normal"][pick] * 2.0 - 1.0
        flat = np.linalg.norm(slope[:, :2], axis=1, keepdims=True)
        slope[:, :2] *= np.minimum(most / np.maximum(flat, 1e-6), 1.0)
        slope[:, 2] = np.sqrt(1.0 - (slope[:, :2] ** 2).sum(1))
        raw["normal"][pick] = slope * 0.5 + 0.5


def sealed(shade: np.ndarray, good: np.ndarray) -> np.ndarray:
    """Texels in total darkness: a lining, or a boot's top deep in its cuff. They take their neighbours' values instead, so
    that no black line comes to light when a joint bends. Judged in blocks of 8 x 8, since a single texel is noisy."""
    n = shade.shape[0] // 8
    light = (shade * good).reshape(n, 8, n, 8).sum((1, 3)) / np.maximum(good.reshape(n, 8, n, 8).sum((1, 3)), 1)
    return (light < 0.03).repeat(8, 0).repeat(8, 1)


def _plain(raw: dict, island: np.ndarray) -> None:
    """An island that mostly missed lies hidden or shows a hollow, like the underside of Lite's brim. Scraps of picture on
    it look torn, so it gets the middle value of what it did hit, and no relief."""
    label, hit = island.ravel(), raw["hit"].ravel()
    count = int(label.max()) + 1
    size = np.bincount(label[label >= 0], minlength=count)
    met = np.bincount(label[(label >= 0) & hit], minlength=count)
    for k in np.where((met < 0.45 * size) & (met > 0))[0]:
        spots = label == k
        for name in PASSES:
            flat = raw[name].reshape(-1, 3)
            flat[spots] = (0.5, 0.5, 1.0) if name == "normal" else np.median(flat[spots & hit], 0)
        hit[spots] = True


def _corners(low) -> np.ndarray:
    uv = np.empty(len(low.data.loops) * 2)
    low.data.uv_layers[0].data.foreach_get("uv", uv)
    return uv.reshape(-1, 3, 2)


def _islands(low) -> np.ndarray:
    ids = np.empty(len(low.data.loops), np.int32)
    low.data.loops.foreach_get("vertex_index", ids)
    return islands(ids.reshape(-1, 3), _corners(low))


def triangles_of(low, size: int) -> np.ndarray:
    """The triangle each texel's centre lies in, or -1."""
    out = np.full((size, size), -1, np.int32)
    for number, ((ax, ay), (bx, by), (cx, cy)) in enumerate(_corners(low) * size - 0.5):
        area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
        x0, x1 = math.ceil(min(ax, bx, cx)), math.floor(max(ax, bx, cx)) + 1
        y0, y1 = math.ceil(min(ay, by, cy)), math.floor(max(ay, by, cy)) + 1
        if x0 >= x1 or y0 >= y1 or abs(area) < 1e-9:
            continue
        x, y = np.arange(x0, x1), np.arange(y0, y1)[:, None]
        u, v = ((x - ax) * (cy - ay) - (cx - ax) * (y - ay)) / area, ((bx - ax) * (y - ay) - (x - ax) * (by - ay)) / area
        out[y0:y1, x0:x1][(u >= 0.0) & (v >= 0.0) & (u + v <= 1.0)] = number
    return out


def _bake(stage: Stage, name: str, size: int) -> np.ndarray:
    material, image = _target(size, f"bake_{name}")
    stage.low.data.materials.clear()
    stage.low.data.materials.append(material)
    bpy.ops.object.bake(
        type="NORMAL" if name == "normal" else "EMIT", use_selected_to_active=True, use_cage=True, cage_object=stage.cage.name,
        max_ray_distance=2.0 * max(REACH.values()), margin=0, use_clear=True, normal_space="TANGENT", normal_g="POS_Y")
    values = np.empty(size * size * 4, np.float32)
    image.pixels.foreach_get(values)
    bpy.data.images.remove(image)
    bpy.data.materials.remove(material)
    return values.reshape(size, size, 4)[..., :3].copy()
