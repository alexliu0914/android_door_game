"""Materials of the R3 infantry: one Principled BSDF per kind of surface.

Base colour, roughness and metallic are plain values so the GLB keeps them; the fine surface
grain is a procedural bump that only Cycles sees.
"""

from __future__ import annotations

import bpy

from . import spec

# name: (palette key, roughness, metallic, coat, sheen, bump scale, bump strength)
SURFACES = {
    "helmet": ("helmet", 0.30, 0.0, 0.55, 0.0, 0.0, 0.0),
    "helmet_rim": ("helmet", 0.34, 0.0, 0.45, 0.0, 0.0, 0.0),
    "helmet_seam": ("helmet", 0.5, 0.0, 0.0, 0.0, 0.0, 0.0),
    "housing": ("housing", 0.36, 0.0, 0.45, 0.0, 0.0, 0.0),
    "thread_cape": ("cape", 0.8, 0.0, 0.0, 0.0, 0.0, 0.0),
    "thread_soft": ("stripe", 0.8, 0.0, 0.0, 0.0, 0.0, 0.0),
    "stripe": ("stripe", 0.55, 0.0, 0.10, 0.2, 900.0, 0.05),
    "gold": ("gold", 0.26, 1.0, 0.0, 0.0, 0.0, 0.0),
    "gold_dark": ("gold", 0.42, 1.0, 0.0, 0.0, 0.0, 0.0),
    "skin": ("skin", 0.48, 0.0, 0.12, 0.0, 0.0, 0.0),
    "skin_plain": ("skin", 0.48, 0.0, 0.12, 0.0, 0.0, 0.0),
    "hair": ("hair", 0.55, 0.0, 0.0, 0.0, 0.0, 0.0),
    "uniform": ("uniform", 0.62, 0.0, 0.0, 0.10, 1400.0, 0.10),
    "cape": ("cape", 0.46, 0.0, 0.10, 0.05, 700.0, 0.06),
    "leather": ("leather", 0.50, 0.0, 0.12, 0.0, 260.0, 0.14),
    "leather_light": ("leather", 0.46, 0.0, 0.15, 0.0, 260.0, 0.12),
    "leather_dark": ("leather_dark", 0.52, 0.0, 0.10, 0.0, 260.0, 0.12),
    "belt": ("belt", 0.55, 0.0, 0.10, 0.0, 260.0, 0.12),
    "glove": ("cream", 0.62, 0.0, 0.0, 0.35, 800.0, 0.05),
    "cream": ("cream", 0.66, 0.0, 0.0, 0.35, 1000.0, 0.07),
    "boot": ("boot", 0.40, 0.0, 0.30, 0.0, 300.0, 0.06),
    "sole": ("sole", 0.82, 0.0, 0.0, 0.0, 500.0, 0.05),
    "gun": ("gun", 0.36, 0.0, 0.25, 0.0, 0.0, 0.0),
    "gun_grey": ("gun_grey", 0.42, 0.0, 0.20, 0.0, 0.0, 0.0),
    "gun_cream": ("gun_cream", 0.50, 0.0, 0.10, 0.0, 0.0, 0.0),
    "gun_orange": ("gun_orange", 0.40, 0.0, 0.25, 0.0, 0.0, 0.0),
    "thread": ("thread", 0.75, 0.0, 0.0, 0.0, 0.0, 0.0),
    "thread_blue": ("thread_blue", 0.75, 0.0, 0.0, 0.0, 0.0, 0.0),
    "lash": ("hair", 0.60, 0.0, 0.0, 0.0, 0.0, 0.0),
    "brow": ("hair", 0.62, 0.0, 0.0, 0.2, 0.0, 0.0),
    "mouth": ("mouth", 0.55, 0.0, 0.0, 0.0, 0.0, 0.0),
    "tongue": ("tongue", 0.42, 0.0, 0.2, 0.0, 0.0, 0.0),
    "teeth": ("teeth", 0.30, 0.0, 0.3, 0.0, 0.0, 0.0),
    "eye_L": ("teeth", 0.16, 0.0, 0.5, 0.0, 0.0, 0.0),
    "eye_R": ("teeth", 0.16, 0.0, 0.5, 0.0, 0.0, 0.0),
}
# The leather lightens where the flap catches the light in the reference.
TINT = {"leather_light": 1.12, "gold_dark": 0.55, "helmet_seam": 0.45, "thread_soft": 0.80, "thread_cape": 1.0}


# R5: (colour, roughness, coat, coat roughness, specular level). The blues get a low specular level:
# white reflections of the lamps were what turned the royal blue of the turnaround violet-grey.
R5 = {
    "helmet": ("#003DB0", 0.36, 0.20, 0.18, 0.16), "helmet_rim": ("#003AA8", 0.42, 0.14, 0.24, 0.18),
    "housing": ("#0A3096", 0.40, 0.20, 0.20, 0.25), "stripe": ("#F4DDBF", 0.60, 0.03, 0.2, 0.3),
    "gold": ("#D9A03A", 0.25, 0.0, 0.1, 0.5),
    "skin": ("#FFC69D", 0.58, 0.0, 0.2, 0.18),
    "brow": ("#22130B", 0.62, 0.0, 0.2, 0.25), "tongue": ("#EC6A58", 0.40, 0.12, 0.1, 0.3),
    # The highlights are painted in the iris; broad lamp reflections only veiled it.
    "eye_L": ("#FFFFFF", 0.30, 0.0, 0.05, 0.0), "eye_R": ("#FFFFFF", 0.30, 0.0, 0.05, 0.0),
}


def _principled(name: str):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    return material, material.node_tree.nodes["Principled BSDF"]


def _set(node, key: str, value) -> None:
    if key in node.inputs:
        node.inputs[key].default_value = value


def _bump(material, node, scale: float, strength: float) -> None:
    tree = material.node_tree
    noise = tree.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 3.0
    coords = tree.nodes.new("ShaderNodeTexCoord")
    bump = tree.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = 0.002
    tree.links.new(coords.outputs["Object"], noise.inputs["Vector"])
    tree.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    tree.links.new(bump.outputs["Normal"], node.inputs["Normal"])


# kind: (bump texture, bump scale, bump strength, value variation, variation scale,
#        roughness swing, roughness scale)
FINISH = {
    "paint": ("noise", 1100.0, 0.035, 0.035, 7.0, 0.05, 9.0),
    "weave": ("weave", 1500.0, 0.22, 0.05, 30.0, 0.05, 60.0),
    "felt": ("noise", 2100.0, 0.20, 0.055, 22.0, 0.05, 45.0),
    "leather": ("voronoi", 700.0, 0.18, 0.03, 16.0, 0.05, 24.0),
    "metal": ("noise", 300.0, 0.02, 0.03, 30.0, 0.07, 38.0),
    "grain": ("noise", 1300.0, 0.10, 0.03, 25.0, 0.04, 40.0),
}
KIND = {
    "helmet": "paint", "helmet_rim": "paint", "housing": "paint", "stripe": "grain",
    "gold": "metal", "gold_dark": "metal", "uniform": "weave", "cape": "felt",
    "leather": "leather", "leather_light": "leather", "leather_dark": "leather", "belt": "leather",
    "glove": "grain", "cream": "grain", "thread_cape": "grain",
}
# Overrides of the plain values for R4B: roughness, coat, sheen.
R4B = {
    "helmet": (0.34, 0.38, 0.0), "helmet_rim": (0.38, 0.30, 0.0), "housing": (0.38, 0.30, 0.0),
    "stripe": (0.58, 0.05, 0.15), "gold": (0.27, 0.0, 0.0), "gold_dark": (0.40, 0.0, 0.0),
    "uniform": (0.78, 0.0, 0.30), "cape": (0.80, 0.0, 0.55), "leather": (0.50, 0.10, 0.0),
    "leather_light": (0.46, 0.12, 0.0), "leather_dark": (0.54, 0.08, 0.0), "belt": (0.52, 0.08, 0.0),
    "skin": (0.52, 0.03, 0.10), "glove": (0.70, 0.0, 0.4), "tongue": (0.36, 0.25, 0.0),
    "mouth": (0.50, 0.15, 0.0), "teeth": (0.28, 0.3, 0.0), "eye_L": (0.20, 0.35, 0.0),
    "eye_R": (0.20, 0.35, 0.0), "brow": (0.70, 0.0, 0.0), "lash": (0.65, 0.0, 0.0),
}


def _finish(material, node, kind: str) -> None:
    """Spatially varying base colour, roughness and normal, all procedural (object space)."""
    bump_kind, scale, strength, value, value_scale, swing, swing_scale = FINISH[kind]
    tree = material.node_tree
    link = tree.links.new
    coords = tree.nodes.new("ShaderNodeTexCoord")

    def noise(sc: float, detail: float = 3.0):
        n = tree.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = sc
        n.inputs["Detail"].default_value = detail
        link(coords.outputs["Object"], n.inputs["Vector"])
        return n.outputs["Fac"]

    def remap(sock, lo: float, hi: float):
        r = tree.nodes.new("ShaderNodeMapRange")
        r.inputs["From Min"].default_value = 0.3
        r.inputs["From Max"].default_value = 0.7
        r.inputs["To Min"].default_value = lo
        r.inputs["To Max"].default_value = hi
        link(sock, r.inputs["Value"])
        return r.outputs["Result"]

    base = tuple(node.inputs["Base Color"].default_value)
    hsv = tree.nodes.new("ShaderNodeHueSaturation")
    hsv.inputs["Color"].default_value = base
    link(remap(noise(value_scale, 2.0), 1.0 - value, 1.0 + value), hsv.inputs["Value"])
    link(hsv.outputs["Color"], node.inputs["Base Color"])
    rough = node.inputs["Roughness"].default_value
    link(remap(noise(swing_scale, 2.0), rough - swing, rough + swing), node.inputs["Roughness"])

    if bump_kind == "voronoi":
        tex = tree.nodes.new("ShaderNodeTexVoronoi")
        tex.feature = "SMOOTH_F1"
        tex.inputs["Scale"].default_value = scale
        link(coords.outputs["Object"], tex.inputs["Vector"])
        height = tex.outputs["Distance"]
    elif bump_kind == "weave":
        waves = []
        for direction in ("X", "Y"):
            w = tree.nodes.new("ShaderNodeTexWave")
            w.wave_type = "BANDS"
            w.bands_direction = direction
            w.inputs["Scale"].default_value = scale
            w.inputs["Distortion"].default_value = 0.6
            w.inputs["Detail Scale"].default_value = 3.0
            link(coords.outputs["Object"], w.inputs["Vector"])
            waves.append(w.outputs["Fac"])
        mix = tree.nodes.new("ShaderNodeMath")
        mix.operation = "MAXIMUM"
        link(waves[0], mix.inputs[0])
        link(waves[1], mix.inputs[1])
        height = mix.outputs[0]
    else:
        height = noise(scale, 4.0)
    bump = tree.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = 0.0006
    link(height, bump.inputs["Height"])
    link(bump.outputs["Normal"], node.inputs["Normal"])
    if "Coat Normal" in node.inputs and kind == "leather":
        link(bump.outputs["Normal"], node.inputs["Coat Normal"])


def make(mode: str = "color", eye_textures: dict | None = None) -> dict:
    """mode 'gray' gives every surface the same clay; 'color' the painted materials."""
    out = {}
    if mode == "gray":
        clay, node = _principled("R3_Clay")
        _set(node, "Base Color", (0.60, 0.60, 0.61, 1.0))
        _set(node, "Roughness", 0.62)
        return {name: clay for name in SURFACES}
    for name, (key, rough, metal, coat, sheen, scale, strength) in SURFACES.items():
        material, node = _principled(f"R3_{name}")
        colour = list(spec.hex_to_linear(spec.PALETTE[key]))
        tint = TINT.get(name, 1.0)
        colour = [min(c * tint, 1.0) for c in colour[:3]] + [1.0]
        if name in R4B:
            rough, coat, sheen = R4B[name]
        _set(node, "Base Color", colour)
        _set(node, "Roughness", rough)
        _set(node, "Metallic", metal)
        _set(node, "Coat Weight", coat)
        _set(node, "Coat Roughness", 0.16)
        _set(node, "Sheen Weight", sheen)
        _set(node, "Sheen Roughness", 0.45)
        if name in R5:
            hexa, rough, coat, coat_rough, level = R5[name]
            for key_, value in (("Base Color", spec.hex_to_linear(hexa)), ("Roughness", rough), ("Coat Weight", coat),
                                ("Coat Roughness", coat_rough), ("Specular IOR Level", level)):
                _set(node, key_, value)
        if name.startswith("skin"):
            _set(node, "Subsurface Weight", 0.12)
            _set(node, "Subsurface Radius", (0.008, 0.0040, 0.0025))
            _set(node, "Subsurface Scale", 1.0)
        if name == "tongue":
            _set(node, "Subsurface Weight", 0.3)
            _set(node, "Subsurface Radius", (0.010, 0.004, 0.003))
        if name in KIND:
            _finish(material, node, KIND[name])
        out[name] = material
    _blush(out["skin"])
    for tag, path in (eye_textures or {}).items():
        material = out[f"eye_{tag}"]
        tree = material.node_tree
        image = tree.nodes.new("ShaderNodeTexImage")
        image.image = bpy.data.images.load(path)
        image.extension = "EXTEND"
        tree.links.new(image.outputs["Color"], tree.nodes["Principled BSDF"].inputs["Base Color"])
    return out


def _blush(material) -> None:
    """Warm cheeks and nose tip from the per-vertex blush weight the head mesh carries."""
    tree = material.node_tree
    node = tree.nodes["Principled BSDF"]
    attr = tree.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "blush"
    mix = tree.nodes.new("ShaderNodeMixRGB")
    mix.inputs["Color1"].default_value = node.inputs["Base Color"].default_value
    mix.inputs["Color2"].default_value = spec.hex_to_linear(spec.PALETTE["blush"])
    scale = tree.nodes.new("ShaderNodeMath")
    scale.operation = "MULTIPLY"
    scale.inputs[1].default_value = 0.75
    tree.links.new(attr.outputs["Fac"], scale.inputs[0])
    tree.links.new(scale.outputs[0], mix.inputs["Fac"])
    tree.links.new(mix.outputs["Color"], node.inputs["Base Color"])


def variant(table: dict, name: str, colour: str, rough: float = 0.5, metal: float = 0.0, coat: float = 0.0,
            sheen: float = 0.0, kind: str | None = None, level: float = 0.5):
    """R5: a part's own extra material. In clay mode it is the shared clay. colour is sRGB hex."""
    if name in table:
        return table[name]
    if table["helmet"].name.startswith("R3_Clay"):
        table[name] = table["helmet"]
        return table[name]
    material, node = _principled(f"R5_{name}")
    _set(node, "Base Color", spec.hex_to_linear(colour))
    for key, value in (("Roughness", rough), ("Metallic", metal), ("Coat Weight", coat), ("Coat Roughness", 0.16),
                       ("Sheen Weight", sheen), ("Sheen Roughness", 0.45),
                       ("Specular IOR Level", level)):
        _set(node, key, value)
    if kind:
        _finish(material, node, kind)
    table[name] = material
    return material
