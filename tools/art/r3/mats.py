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
}
# The leather lightens where the flap catches the light in the reference.
TINT = {"leather_light": 1.12, "gold_dark": 0.55}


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


def make(mode: str = "color", face_texture: str | None = None) -> dict:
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
        _set(node, "Base Color", colour)
        _set(node, "Roughness", rough)
        _set(node, "Metallic", metal)
        _set(node, "Coat Weight", coat)
        _set(node, "Coat Roughness", 0.12)
        _set(node, "Sheen Weight", sheen)
        _set(node, "Sheen Roughness", 0.5)
        if name.startswith("skin"):
            _set(node, "Subsurface Weight", 0.25)
            _set(node, "Subsurface Radius", (0.012, 0.006, 0.004))
            _set(node, "Subsurface Scale", 1.0)
        if scale:
            _bump(material, node, scale, strength)
        out[name] = material
    if face_texture:
        material = out["skin"]
        tree = material.node_tree
        image = tree.nodes.new("ShaderNodeTexImage")
        image.image = bpy.data.images.load(face_texture)
        image.extension = "EXTEND"
        tree.links.new(image.outputs["Color"], tree.nodes["Principled BSDF"].inputs["Base Color"])
    return out
