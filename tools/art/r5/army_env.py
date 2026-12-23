"""The two environments of the army shots. 'A' is the current game's flat look, 'B' the showcase lane."""
from __future__ import annotations

import math
import random

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

import army_shapes as sh
from army_shapes import add, finish, g, mat, srgb

GATE_Z = -17.0
FONTS = ("/usr/share/fonts/opentype/inter/InterDisplay-ExtraBold.otf", "/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")


def _sun(direction_to_sun, strength, colour, angle_deg, shadow=True):
    data = bpy.data.lights.new("ArmySun", "SUN")
    data.energy, data.color, data.angle, data.use_shadow = strength, colour, math.radians(angle_deg), shadow
    obj = bpy.data.objects.new("ArmySun", data)
    obj.rotation_euler = g(*direction_to_sun).to_track_quat("Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _world():
    world = bpy.context.scene.world or bpy.data.worlds.new("ArmyWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    tree = world.node_tree
    tree.nodes.clear()
    return tree, tree.nodes.new, tree.links.new


def _plane(name, x0, x1, z0, z1, y, material):
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(g(x, y, z)) for x, z in ((x0, z1), (x0, z0), (x1, z0), (x1, z1))])
    mesh = finish(name, bm, [material], False)
    if mesh.polygons[0].normal.z < 0:
        mesh.flip_normals()
    return add(name, mesh)


def _text(body, at, size, material, depth=0.0, fat=0.0, shadow=False):
    curve = bpy.data.curves.new("Caption", "FONT")
    curve.body, curve.size, curve.align_x, curve.align_y = body, size, "CENTER", "CENTER"
    for path in FONTS:
        try:
            curve.font = bpy.data.fonts.load(path, check_existing=True)
            break
        except RuntimeError:
            continue
    curve.extrude, curve.offset = depth, fat
    curve.materials.append(material)
    obj = bpy.data.objects.new("Caption", curve)
    # Reads from +z (the camera side), upright.
    obj.matrix_world = Matrix.Translation(g(*at)) @ Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0))).to_4x4()
    bpy.context.scene.collection.objects.link(obj)
    obj["env"] = 1
    obj.visible_shadow = shadow
    return obj


def _glow_panel(name, x0, x1, height, z, colour, edge, alpha, border, strength=1.0):
    """A translucent wall with a bright edge, unlit, like gate_panel.gdshader."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    new, link = t.nodes.new, t.links.new
    uv = new("ShaderNodeTexCoord")
    sep = new("ShaderNodeSeparateXYZ")
    link(uv.outputs["Object"], sep.inputs[0])

    def math_(op, a, b=None):
        n = new("ShaderNodeMath")
        n.operation = op
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                link(v, n.inputs[i])
        return n.outputs[0]

    w = x1 - x0
    dx = math_("SUBTRACT", w / 2, math_("ABSOLUTE", sep.outputs["X"]))
    dz = math_("SUBTRACT", height / 2, math_("ABSOLUTE", sep.outputs["Z"]))
    d = math_("MINIMUM", dx, dz)
    line = math_("LESS_THAN", d, border)
    halo = math_("POWER", math_("MAXIMUM", math_("SUBTRACT", 1.0, math_("DIVIDE", d, 0.55)), 0.0), 2.0)
    low = math_("ADD", 0.8, math_("MULTIPLY", math_("DIVIDE", sep.outputs["Z"], -height), 0.4))
    a = math_("MINIMUM", math_("ADD", math_("ADD", math_("MULTIPLY", low, alpha), math_("MULTIPLY", halo, 0.35 if strength != 1.0 else 0.0)),
                               math_("MULTIPLY", line, 0.9)), 1.0)
    mix = new("ShaderNodeMix")
    mix.data_type = "RGBA"
    link(math_("MAXIMUM", line, math_("MULTIPLY", halo, 0.45 if strength != 1.0 else 0.0)), mix.inputs["Factor"])
    mix.inputs[6].default_value, mix.inputs[7].default_value = srgb(*colour), srgb(*edge)
    emit, clear, blend, out = (new(k) for k in ("ShaderNodeEmission", "ShaderNodeBsdfTransparent", "ShaderNodeMixShader", "ShaderNodeOutputMaterial"))
    emit.inputs["Strength"].default_value = strength
    link(mix.outputs[2], emit.inputs["Color"])
    link(a, blend.inputs[0])
    link(clear.outputs[0], blend.inputs[1])
    link(emit.outputs[0], blend.inputs[2])
    link(blend.outputs[0], out.inputs["Surface"])
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((sx * w / 2, 0, sz * height / 2)) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    obj = add(name, finish(name, bm, [m], False), ((x0 + x1) / 2, height / 2, z))
    obj.visible_shadow = False
    obj.visible_diffuse = strength != 1.0
    return obj


# --- A: the game as it is --------------------------------------------------------------------
def build_a() -> dict:
    """scenes/battle.tscn and battle_view.gd: flat colours, one sun, constant ambient, no shadows."""
    scene = bpy.context.scene
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = 0.0
    tree, new, link = _world()
    out, mix, path = new("ShaderNodeOutputWorld"), new("ShaderNodeMixShader"), new("ShaderNodeLightPath")
    sky, ambient = new("ShaderNodeBackground"), new("ShaderNodeBackground")
    sky.inputs[0].default_value = srgb(0.55, 0.74, 0.9)
    ambient.inputs[0].default_value = srgb(0.75, 0.78, 0.85)
    ambient.inputs[1].default_value = 0.5
    link(path.outputs["Is Diffuse Ray"], mix.inputs[0])
    link(sky.outputs[0], mix.inputs[1])
    link(ambient.outputs[0], mix.inputs[2])
    link(mix.outputs[0], out.inputs[0])
    # The light shines along its -Z: (0, -0.866, -0.5), energy 1. Godot's energy 1 is Blender's pi.
    _sun((0.0, 0.866025, 0.5), math.pi, (1, 1, 1), 0.0, shadow=False)
    flat = dict(rough=1.0, spec=0.2)
    lane = _plane("Lane", -4.5, 4.5, -180, 20, 0.0, mat("LaneA", srgb(0.33, 0.37, 0.43), **flat))
    ground = _plane("Ground", -120, 120, -180, 20, -0.02, mat("GroundA", srgb(0.36, 0.52, 0.33), **flat))
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((8.6, 0.25, 0.02, 1)))
    mark = finish("MarkA", bm, [mat("MarkA", srgb(0.4, 0.44, 0.5), **flat)], False)
    things = [lane, ground] + [add("Mark", mark, (0, 0.01, 10.0 - 4.0 * i)) for i in range(24)]
    # The game's grunt is a red capsule, radius 0.35, 1.2 m tall.
    bm = bmesh.new()
    sh.pill(bm, (0, 0, 0.35), (0, 0, 0.85), 0.35, 0.35, 0, 16)
    grunt = finish("GruntA", bm, [mat("GruntA", srgb(0.85, 0.2, 0.2), **flat)])
    things += [add("Grunt", grunt, (x, 0, z)) for x, z in ((-2.6, -26), (2.5, -27.5), (0.4, -29), (-1.4, -32), (2.0, -34), (-3.1, -36))]
    white, black = mat("TextA", "#FFFFFF", emit=1.0), mat("TextEdgeA", "#101010")
    for m in (white,):
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0, 0, 0, 1)
    for x0, x1, body, tint, edge in ((-4.44, -0.06, "+25", (0.15, 0.45, 1.0), (0.65, 0.88, 1.0)),
                                     (0.06, 4.44, "\u221210", (1.0, 0.2, 0.2), (1.0, 0.65, 0.6))):
        things.append(_glow_panel("GateA", x0, x1, 3.0, GATE_Z, tint, edge, 0.42, 0.07))
        # GateSlot: letters of 1.25 m, centred 1.9 m up, with a dark outline.
        things.append(_text(body, ((x0 + x1) / 2, 1.9, GATE_Z + 0.03), 1.25, black, fat=0.045))
        things.append(_text(body, ((x0 + x1) / 2, 1.9, GATE_Z + 0.06), 1.25, white))
    for o in things:  # nothing darkens anything else in the game's renderer
        o.visible_shadow = o.visible_diffuse = o.visible_glossy = False
    return {"soldier_shadow": False}


# --- B: the showcase lane --------------------------------------------------------------------
def _shore(z: float, side: int) -> float:
    """Half width of the land at this z."""
    p = Vector((z * 0.085, side * 9.0, 0.0))
    near = 9.4 + 2.4 * noise.noise(p) + 0.8 * noise.noise(p * 3.7)
    return near - 2.2 * min(max((-z - 6) / 22.0, 0.0), 1.0)


def _land_height(x: float, z: float) -> float:
    ax = abs(x)
    shore = _shore(z, 1 if x > 0 else -1)
    t = min(max((ax - (shore - 2.6)) / 3.4, 0.0), 1.0)
    bumps = 0.10 * noise.noise(Vector((x * 0.7, z * 0.7, 3.0)))
    return 0.05 + bumps * min((ax - 4.9) * 0.8, 1.0) - 2.4 * t * t * (3 - 2 * t)


SEA_Y = -0.95


def _terrain(grass, sand):
    bm = bmesh.new()
    for side in (-1, 1):
        xs = [4.85 + 9.0 * (i / 34) for i in range(35)]
        zs = [27 - 0.5 * k for k in range(272)]
        rows = [[bm.verts.new(g(side * x, _land_height(side * x, z), z)) for x in xs] for z in zs]
        for a, b in zip(rows[:-1], rows[1:]):
            for i in range(34):
                bm.faces.new((a[i], a[i + 1], b[i + 1], b[i])).material_index = 0
    m = grass
    t, ns, link, bsdf = sh.nodes(m)
    geo, sep, ramp, tex, add_ = (ns.new(k) for k in ("ShaderNodeNewGeometry", "ShaderNodeSeparateXYZ", "ShaderNodeValToRGB", "ShaderNodeTexNoise", "ShaderNodeMath"))
    link(geo.outputs["Position"], sep.inputs[0])
    tex.inputs["Scale"].default_value = 1.6
    link(geo.outputs["Position"], tex.inputs["Vector"])
    add_.operation = "MULTIPLY_ADD"
    link(tex.outputs["Fac"], add_.inputs[0])
    add_.inputs[1].default_value = 0.35
    link(sep.outputs["Z"], add_.inputs[2])
    # height + noise: wet sand, sand, then two greens
    els = ramp.color_ramp.elements
    stops = [(0.0, "#C9B07A"), (0.33, "#F0DCA6"), (0.42, "#EFD998"), (0.47, "#7DB53F"), (0.56, "#5FA334"), (0.66, "#4C922E")]
    while len(els) < len(stops):
        els.new(0.5)
    for e, (p, c) in zip(els, stops):
        e.position, e.color = p, srgb(c)
    rng = ns.new("ShaderNodeMapRange")
    rng.inputs["From Min"].default_value, rng.inputs["From Max"].default_value = -1.2, 0.8
    link(add_.outputs[0], rng.inputs["Value"])
    link(rng.outputs[0], ramp.inputs[0])
    link(ramp.outputs[0], bsdf.inputs["Base Color"])
    return add("Land", finish("Land", bm, [m]))


def _sea():
    m = mat("Sea", "#1296C8", rough=0.12, spec=0.35)
    t, ns, link, bsdf = sh.nodes(m)
    bm = bmesh.new()
    xs = [-900, -300, -150, -90, -55, -36] + [-26 + 0.8 * i for i in range(66)] + [36, 55, 90, 150, 300, 900]
    zs = [30 - 0.8 * k for k in range(165)] + [-110, -135, -175, -240, -400, -900]
    layer = bm.verts.layers.float.new("depth")
    rows = []
    for z in zs:
        row = []
        for x in xs:
            v = bm.verts.new(g(x, SEA_Y, z))
            # 0 at the waterline, 1 in open water: colours the shallows and places the foam.
            shallow = min(max(SEA_Y - _land_height(x, z), 0.0), 1.4) / 1.4 if abs(x) < 14 and z > -108 else 1.0
            away = max(abs(x) - 9, -100 - z, 0.0) / 30.0
            v[layer] = shallow * 0.55 + 0.45 * min(away, 1.0)
            row.append(v)
        rows.append(row)
    for a, b in zip(rows[:-1], rows[1:]):
        for i in range(len(xs) - 1):
            bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    attr, ramp, geo, wave, bump, foam, cmp_, mixc = (ns.new(k) for k in (
        "ShaderNodeAttribute", "ShaderNodeValToRGB", "ShaderNodeNewGeometry", "ShaderNodeTexNoise", "ShaderNodeBump", "ShaderNodeTexNoise",
        "ShaderNodeMath", "ShaderNodeMix"))
    attr.attribute_name = "depth"
    els = ramp.color_ramp.elements
    els.new(0.5), els.new(0.3)
    for e, (p, c) in zip(els, ((0.0, "#9BF0E2"), (0.22, "#3FD3D6"), (0.55, "#18A9D2"), (1.0, "#0F7FC0"))):
        e.position, e.color = p, srgb(c)
    link(attr.outputs["Fac"], ramp.inputs[0])
    for tex, scale, detail in ((wave, 0.9, 3.0), (foam, 2.2, 3.0)):
        tex.inputs["Scale"].default_value, tex.inputs["Detail"].default_value = scale, detail
        link(geo.outputs["Position"], tex.inputs["Vector"])
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = 0.35, 0.25
    link(wave.outputs["Fac"], bump.inputs["Height"])
    link(bump.outputs["Normal"], bsdf.inputs["Normal"])
    # foam where the water is shallower than a noisy limit
    cmp_.operation = "MULTIPLY_ADD"
    link(foam.outputs["Fac"], cmp_.inputs[0])
    cmp_.inputs[1].default_value, cmp_.inputs[2].default_value = 0.22, -0.02
    less = ns.new("ShaderNodeMath")
    less.operation = "LESS_THAN"
    link(attr.outputs["Fac"], less.inputs[0])
    link(cmp_.outputs[0], less.inputs[1])
    mixc.data_type = "RGBA"
    link(less.outputs[0], mixc.inputs["Factor"])
    link(ramp.outputs[0], mixc.inputs[6])
    mixc.inputs[7].default_value = srgb("#F2FFFD")
    link(mixc.outputs[2], bsdf.inputs["Base Color"])
    return add("Sea", finish("Sea", bm, [m]))


def _road(rnd):
    m = mat("Asphalt", "#565C6A", rough=0.78, spec=0.35)
    t, ns, link, bsdf = sh.nodes(m)
    geo, brick, noise_, mix = (ns.new(k) for k in ("ShaderNodeNewGeometry", "ShaderNodeTexBrick", "ShaderNodeTexNoise", "ShaderNodeMix"))
    link(geo.outputs["Position"], brick.inputs["Vector"])
    brick.inputs["Color1"].default_value, brick.inputs["Color2"].default_value = srgb("#646A77"), srgb("#5C626F")
    brick.inputs["Mortar"].default_value = srgb("#4B505C")
    for key, v in (("Scale", 1.0), ("Mortar Size", 0.014), ("Mortar Smooth", 0.4), ("Brick Width", 1.5), ("Row Height", 1.05), ("Bias", 0.0)):
        brick.inputs[key].default_value = v
    noise_.inputs["Scale"].default_value = 0.35
    link(geo.outputs["Position"], noise_.inputs["Vector"])
    mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
    mix.inputs["Factor"].default_value = 0.35
    link(brick.outputs["Color"], mix.inputs[6])
    link(noise_.outputs["Fac"], mix.inputs[7])
    link(mix.outputs[2], bsdf.inputs["Base Color"])
    _plane("Road", -4.55, 4.55, -108, 27, 0.0, m)
    white = mat("RoadPaint", "#F4F1E8", rough=0.6)
    cream = mat("RoadEdge", "#D9D2C2", rough=0.7)
    for i in range(37):
        z = 25 - 3.6 * i
        _plane("Dash", -0.09, 0.09, z - 1.7, z, 0.004, white)
    for s in (-1, 1):
        _plane("Edge", min(s * 4.22, s * 4.32), max(s * 4.22, s * 4.32), -108, 27, 0.004, cream)

    # Low walls: rounded blocks 0.40 high and a pillar every third block. Their inner face is the
    # lane edge, 4.5 m out.
    stone = mat("Stone", "#CFCBC4", rough=0.8)
    stone2 = mat("StoneDark", "#B4B2B1", rough=0.8)
    accent = mat("PillarBand", "#F2B632", rough=0.45, coat=0.2)
    blocks = []
    for k, m_ in enumerate((stone, mat("Stone2", "#C3C0BC", rough=0.8))):
        bm = bmesh.new()
        sh.rbox(bm, (0.42, 2.36, 0.40), (0, 0, 0.20), 0.05)
        blocks.append(finish(f"Block{k}", bm, [m_]))
    bm = bmesh.new()
    sh.rbox(bm, (0.60, 0.60, 0.70), (0, 0, 0.35), 0.05)
    sh.rbox(bm, (0.72, 0.72, 0.13), (0, 0, 0.75), 0.05, 1)
    sh.rbox(bm, (0.625, 0.625, 0.09), (0, 0, 0.56), 0.03, 2)
    pillar = finish("Pillar", bm, [stone2, stone, accent])
    for s in (-1, 1):
        for i in range(56):
            z = 25.8 - 2.4 * i
            add("Block", blocks[rnd.randrange(2)], (s * 4.72, 0, z - 1.2))
            if i % 3 == 0:
                add("Pillar", pillar, (s * 4.82, 0, z))


def _patches(z: float, side: int, seed: float) -> float:
    """Slow noise along the verge: planting comes in drifts with lawn between, not as confetti."""
    return noise.noise(Vector((z * 0.16, side * 5.0 + seed, seed)))


def _greenery(rnd):
    # Close, slightly dull greens: the verge reads as one soft mass and leaves the contrast to the army.
    leafy = [mat(f"Leaf{i}", c, rough=0.75, spec=0.2) for i, c in enumerate(("#4C8F3E", "#569A42", "#61A448", "#457F3A"))]
    dark = [mat("BushCore", "#3A7A32", rough=0.9, spec=0.1)] + leafy[:3]
    plants = [sh.plant(i, leafy) for i in range(4)]
    bushes = [sh.bush(i + 10, dark) for i in range(3)]
    flower = sh.flower([mat("Petal", "#E0383E", rough=0.5), mat("Stamen", "#FFC93C", rough=0.5)])
    trunk, nut = mat("Trunk", "#A87B4B", rough=0.8), mat("Coconut", "#6E4322", rough=0.6)
    palms = [sh.palm(i, [trunk, nut, leafy[0], leafy[1]], 4.4 + 0.5 * i, 0.8 + 0.25 * i) for i in range(2)]
    for s in (-1, 1):
        for i in range(118):
            z = 25 - 0.95 * i + rnd.uniform(-0.3, 0.3)
            outer = max(_shore(z, s) - 2.4, 5.9)
            thick = _patches(z, s, 1.0)
            # A low hedge of big round bushes along the wall...
            if thick > -0.22:
                x = s * rnd.uniform(5.55, 5.95)
                add("Bush", rnd.choice(bushes), (x, _land_height(x, z) - 0.08, z), rnd.uniform(0, 6.28), rnd.uniform(1.0, 1.35))
            # ...and leafy plants behind it, only where the drift is thick.
            if thick > 0.05:
                x = s * rnd.uniform(6.2, max(outer, 6.3))
                add("Plant", rnd.choice(plants), (x, _land_height(x, z), z), rnd.uniform(0, 6.28), rnd.uniform(0.95, 1.35))
        for z in ((-5.5, -19.0, -36.0) if s < 0 else (3.0, -12.0, -27.0, -44.0)):
            x = s * 5.85
            add("Bush", bushes[1], (x, _land_height(x, z) - 0.08, z - 0.1), 0.7, 1.3)
            for k in range(3):
                add("Flower", flower, (x + (k - 1) * 0.42, 0.80 + 0.10 * (k % 2), z + rnd.uniform(-0.35, 0.35)), rnd.uniform(-0.5, 0.5), rnd.uniform(1.15, 1.45), (-0.8, rnd.uniform(-0.3, 0.3)))
    # Far enough up the road that no crown is cut by the frame at any of the tested pitches.
    for s, z, k, sc in ((-1, -20.0, 0, 1.0), (1, -25.5, 1, 1.0), (-1, -34.0, 1, 1.05), (1, -43.0, 0, 1.1), (-1, -54.0, 0, 1.1)):
        # The trunk leans towards the sea, so the crown never covers the lane.
        x = s * 6.7
        add("Palm", palms[k], (x, _land_height(x, z) - 0.05, z), math.pi if s > 0 else 0.0, sc)
    wood = [mat("CrateFrame", "#B9793B", rough=0.6), mat("CratePlank", "#D9A05B", rough=0.65)]
    box = sh.crate(wood)
    for x, z, yaw, sc in ((-5.75, -9.0, 0.12, 1.0), (5.8, -6.0, -0.2, 1.05), (5.8, -22.0, 0.15, 1.0)):
        add("Crate", box, (x, 0.05, z), yaw, sc)


def _far(rnd):
    stone = mat("Rock", "#9C9893", rough=0.85)
    t, ns, link, bsdf = sh.nodes(stone)
    geo, sep, ramp, mixc, tex, sum_ = (ns.new(k) for k in ("ShaderNodeNewGeometry", "ShaderNodeSeparateXYZ", "ShaderNodeValToRGB", "ShaderNodeMix", "ShaderNodeTexNoise", "ShaderNodeMath"))
    link(geo.outputs["Position"], tex.inputs["Vector"])
    tex.inputs["Scale"].default_value = 0.5
    ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = srgb("#8A8781"), srgb("#BDB6AA")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.35, 0.65
    link(tex.outputs["Fac"], ramp.inputs[0])
    link(ramp.outputs[0], bsdf.inputs["Base Color"])
    green = stone.copy()
    green.name = "RockGreen"
    t, ns, link, bsdf = sh.nodes(green)
    geo = next(n for n in ns if n.type == "NEW_GEOMETRY")
    ramp = next(n for n in ns if n.type == "VALTORGB")
    sep, less, mixc = ns.new("ShaderNodeSeparateXYZ"), ns.new("ShaderNodeMapRange"), ns.new("ShaderNodeMix")
    link(geo.outputs["Normal"], sep.inputs[0])
    less.inputs["From Min"].default_value, less.inputs["From Max"].default_value = 0.55, 0.72
    link(sep.outputs["Z"], less.inputs["Value"])
    mixc.data_type = "RGBA"
    link(less.outputs[0], mixc.inputs["Factor"])
    link(ramp.outputs[0], mixc.inputs[6])
    mixc.inputs[7].default_value = srgb("#79AE4C")
    link(mixc.outputs[2], bsdf.inputs["Base Color"])
    rocks = [sh.rock(i, stone) for i in range(5)]
    # Few, big and in families of three: a lone pebble every metre read as a dotted pattern.
    def family(x, z, size, spread):
        for k, (dx, dz, m) in enumerate(((0.0, 0.0, 1.0), (1.15, 0.55, 0.62), (-0.35, 1.1, 0.45))):
            px, pz = x + math.copysign(dx * spread, x), z + dz * spread
            add("SeaRock", rocks[(int(abs(z)) + k) % 5], (px, SEA_Y - 0.12 * size, pz), rnd.uniform(0, 6.28), size * m)

    for s, spots in ((-1, ((9.0, 4.4, 1.5), (-8.0, 1.0, 1.7), (-31.0, 3.4, 2.1), (-62.0, 6.0, 2.6))),
                     (1, ((1.5, 2.2, 1.6), (-17.0, 3.0, 2.0), (-46.0, 5.0, 2.5)))):
        for z, off, size in spots:
            family(s * (_shore(z, s) + off), z, size, size)
    isle = [sh.rock(20 + i, green, 1.0, 5, 0.5) for i in range(4)]
    # The lane runs up to a headland; two more islands stand off to the sides.
    for x, z, sx, sy, k in ((-13, -110, 13, 7.5, 0), (1, -114, 14, 10.5, 1), (15, -111, 12, 7.0, 2), (27, -118, 9, 4.8, 3), (-28, -120, 9, 5.0, 3),
                            (-55, -140, 13, 9.0, 1), (60, -150, 15, 10.0, 0), (38, -78, 5, 3.6, 2), (-34, -66, 4.4, 3.4, 0)):
        add("Isle", isle[k], (x, SEA_Y - 0.4, z), k * 1.3, (sx, sx * 0.62, sy))
    # A rock arch, own shape: two legs and a lintel of the same boulders.
    for x, y, sx, sy, k in ((36, 2.5, 3.0, 6.5, 1), (49, 2.5, 3.4, 6.5, 2), (42.5, 9.2, 9.6, 2.6, 0)):
        add("Arch", isle[k], (x, SEA_Y + y, -104), k * 0.7, (sx, 3.0, sy))
    cloud = mat("Cloud", "#FFFFFF", rough=1.0, spec=0.0, emit=0.28)
    for c in range(9):
        bm = bmesh.new()
        for i in range(8):
            a = (i - 3.5) / 3.5
            sh.ball(bm, (a * 13, rnd.uniform(-2, 2), rnd.uniform(0, 2.2) + 3.2 * (1 - a * a)), 5.6 * (1.15 - a * a * 0.7) * rnd.uniform(0.8, 1.1), 0, 24)
        obj = add("Cloud", finish("Cloud", bm, [cloud]), (-190 + 47 * c + rnd.uniform(-8, 8), 34 + rnd.uniform(0, 26), -330), 0.0, rnd.uniform(0.7, 1.25))
        obj.visible_shadow = False


def _gate_posts():
    steel, cap = mat("GatePost", "#C9CED8", rough=0.35, metal=0.25, coat=0.3), mat("GateBase", "#7C8596", rough=0.5)
    lights = (mat("LampG", "#5BFF8A", emit=2.0), mat("LampR", "#FF6A5E", emit=2.0), mat("LampY", "#FFE08A", emit=1.5))
    for x, light in ((-4.42, 0), (0.0, 2), (4.42, 1)):
        bm = bmesh.new()
        sh.rbox(bm, (0.40, 0.44, 0.30), (0, 0, 0.15), 0.05, 1)
        sh.rbox(bm, (0.24, 0.28, 2.75), (0, 0, 1.40), 0.05, 0)
        sh.rbox(bm, (0.34, 0.38, 0.20), (0, 0, 2.80), 0.05, 1)
        sh.ball(bm, (0, 0, 2.96), 0.12, 2, 20)
        sh.rbox(bm, (0.07, 0.03, 1.9), (0, 0.145, 1.45), 0.012, 2)
        add("Post", finish("Post", bm, [steel, cap, lights[light]]), (x, 0, GATE_Z))


def build_b() -> dict:
    rnd = random.Random(5)
    scene = bpy.context.scene
    # Khronos PBR Neutral keeps saturated toy colours true and only rolls off the highlights.
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.view_settings.exposure = 0.0
    tree, new, link = _world()
    out, mix, path, sky, amb = (new(k) for k in ("ShaderNodeOutputWorld", "ShaderNodeMixShader", "ShaderNodeLightPath", "ShaderNodeBackground", "ShaderNodeBackground"))
    coord, sep, ramp = new("ShaderNodeTexCoord"), new("ShaderNodeSeparateXYZ"), new("ShaderNodeValToRGB")
    link(coord.outputs["Generated"], sep.inputs[0])
    link(sep.outputs["Z"], ramp.inputs[0])
    els = ramp.color_ramp.elements
    els.new(0.25), els.new(0.08)
    for e, (p, c) in zip(els, ((0.0, "#CDEEFF"), (0.07, "#9BDAFB"), (0.25, "#4FAEF0"), (1.0, "#2E7FD8"))):
        e.position, e.color = p, srgb(c)
    link(ramp.outputs[0], sky.inputs[0])
    amb.inputs[0].default_value, amb.inputs[1].default_value = srgb("#DCE6F4"), 1.0
    link(path.outputs["Is Diffuse Ray"], mix.inputs[0])
    link(sky.outputs[0], mix.inputs[1])
    link(amb.outputs[0], mix.inputs[2])
    link(mix.outputs[0], out.inputs[0])
    # Warm key from behind the camera's right shoulder: lights the backs, shadows fall to the left.
    # A high, wide sun and a second one that casts no shadow: shadows stay soft and never go black, so
    # navy trousers and boots still read between the soldiers.
    _sun((0.62, 1.45, 0.42), 2.0, (1.0, 0.94, 0.84), 11.0)
    _sun((0.62, 1.20, 0.70), 0.95, (1.0, 0.95, 0.88), 16.0, shadow=False)
    _sun((0.0, 0.35, 1.0), 0.45, (0.92, 0.95, 1.0), 20.0, shadow=False)

    _road(rnd)
    _terrain(mat("Grass", "#5FA334", rough=0.85), None)
    _sea()
    _greenery(rnd)
    _far(rnd)
    _gate_posts()
    white = mat("TextB", "#FFFFFF", rough=0.9, spec=0.0, emit=0.95)
    for x0, x1, body, tint, edge in ((-4.28, -0.14, "+25", (0.05, 0.72, 0.28), (0.55, 1.0, 0.65)),
                                     (0.14, 4.28, "\u221210", (0.90, 0.10, 0.10), (1.0, 0.62, 0.56))):
        _glow_panel("GateB", x0, x1, 2.7, GATE_Z, tint, edge, 0.62, 0.06, 1.15)
        rim = mat("TextRim", (*(c * 0.32 for c in srgb(*tint)[:3]), 1.0), rough=0.9, spec=0.0)
        _text(body, ((x0 + x1) / 2, 1.38, GATE_Z + 0.08), 2.15, rim, 0.0, 0.055)
        _text(body, ((x0 + x1) / 2, 1.38, GATE_Z + 0.14), 2.15, white, 0.02, 0.012)
    mats = [mat("BotRed", "#D42A2E", rough=0.32, coat=0.4), mat("BotDark", "#5A1C26", rough=0.45), mat("BotCream", "#F3D9B8", rough=0.5),
            mat("BotEye", "#FFD23A", emit=2.2), mat("BotSteel", "#A9AEBB", rough=0.35, metal=0.6)]
    bot = sh.robot(mats)
    for x, z, h in ((-2.7, -27.0, 1.25), (2.7, -27.6, 1.25), (-1.25, -30.5, 1.25), (1.5, -31.0, 1.25), (3.2, -34.5, 1.25), (-3.2, -34.0, 1.25), (0.0, -38.0, 3.0)):
        add("Bot", bot, (x, 0, z), math.pi, h)
    return {"soldier_shadow": True}


def tracers(half_width: float, count: int, front: float = 0.0, scale: float = 1.0, seed: int = 3, centre: float = 0.0) -> list:
    """Warm bullets flying up the lane from the front row, as in the concept. They are a
    picture prop: their number and spots are not the game's."""
    mesh = bpy.data.meshes.get("Tracer")
    if mesh is None:
        core, tail = mat("TracerCore", "#FFE070", emit=2.2), mat("TracerTail", "#FFAE2E", emit=1.8)
        for m in (core, tail):  # light only, no shading: a streak, not a solid stick
            n = m.node_tree.nodes["Principled BSDF"]
            n.inputs["Base Color"].default_value, n.inputs["Specular IOR Level"].default_value = (0, 0, 0, 1), 0.0
        t, ns, link, bsdf = sh.nodes(tail)
        geo, sep, fade = ns.new("ShaderNodeTexCoord"), ns.new("ShaderNodeSeparateXYZ"), ns.new("ShaderNodeMapRange")
        link(geo.outputs["Object"], sep.inputs[0])
        link(sep.outputs["Y"], fade.inputs["Value"])  # object Y runs back towards the shooter
        fade.inputs["From Min"].default_value, fade.inputs["From Max"].default_value = 0.1, 2.0
        fade.inputs["To Min"].default_value, fade.inputs["To Max"].default_value = 0.8, 0.0
        link(fade.outputs[0], bsdf.inputs["Alpha"])
        bm = bmesh.new()
        sh.pill(bm, (0, -0.25, 0), (0, 0.25, 0), 0.05, 0.045, 0, 12)
        sh.pill(bm, (0, 0.22, 0), (0, 2.0, 0), 0.043, 0.01, 1, 12)
        mesh = finish("Tracer", bm, [core, tail])
    rnd, out = random.Random(seed), []
    for i in range(count):
        # Even columns, shuffled distances, all heading for the gates.
        lane = centre + ((i + 0.5) / count * 2 - 1) * half_width + rnd.uniform(-0.15, 0.15)
        z = front - 1.6 + (GATE_Z + 2.4 - front) * (((i * 5) % count + rnd.uniform(0.1, 0.9)) / count)
        aim = 0.9 * lane if abs(lane) > 1.0 else lane
        x = lane + (aim - lane) * (front - z) / (front - GATE_Z)
        obj = add("Tracer", mesh, (x, 0.75 * scale, z), math.atan2(lane - aim, front - GATE_Z), scale)
        obj.visible_shadow = obj.visible_diffuse = False
        out.append(obj)
    return out


def concept_frame(camera) -> list:
    """The concept's picture frame: a tall palm at the top left, crates on the verge, hibiscus in the
    two lower corners. Set by panel position, so it only fits the concept camera."""
    def at(px, py, depth):
        u = ((px / 343 - camera.shift) * 2 - 1) * camera.tan_x
        v = (1 - 2 * py / 710) * camera.tan_y
        return tuple(camera.origin + depth * (-camera.back + u * camera.right + v * camera.up))

    meshes = {o.name.split(".")[0]: o.data for o in bpy.data.objects if o.name.split(".")[0] in ("Palm", "Crate", "Flower", "Plant", "Bot")}
    out = []
    out.append(add("FramePalm", meshes["Palm"], at(6, 218, 34.0), math.pi, 1.38))
    # The robots stand beyond the gate, in sight above it; the usual ones
    # are hidden behind it from this low. Rows and sizes follow our road, which ends lower in the frame.
    for px, foot, tall in ((186, 136, 52), (156, 127, 20), (146, 143, 27), (216, 127, 20), (226, 143, 27)):
        x, z = camera.ground(np.array([px / 343]) * camera.size[0], np.array([foot / 710]) * camera.size[1])[0]
        depth = -((np.array([x, 0.0, z]) - camera.origin) @ camera.back)
        out.append(add("FrameBot", meshes["Bot"], (x, 0, z), math.pi, tall / 710 * 2 * camera.tan_y * depth / 0.98))
    for px, py, depth, yaw in ((30, 262, 28.0, 0.15), (12, 352, 21.0, 0.1), (322, 256, 28.0, -0.15)):
        out.append(add("FrameCrate", meshes["Crate"], at(px, py, depth), yaw, 1.7 if depth > 25 else 1.6))
    for sx, px in ((-1, 18), (1, 330)):
        for k, (dx, dy, size) in enumerate(((0, 30, 0.55), (24, 52, 0.55), (-14, 2, 0.5), (46, 72, 0.5), (2, 66, 0.55))):
            out.append(add("FramePlant", meshes["Plant"], at(px + sx * -dx, 672 + dy, 6.0 + 0.1 * k), 1.3 * k, size, (-0.5, 0.0)))
        out.append(add("FrameFlower", meshes["Flower"], at(px - sx * 10, 676, 5.4), 0.4, 0.95, (-1.0, 0.0)))
    for o in out:
        o.visible_shadow = o.visible_diffuse = False
    return out


def build(env: str) -> dict:
    return {"A": build_a, "B": build_b}[env]()
