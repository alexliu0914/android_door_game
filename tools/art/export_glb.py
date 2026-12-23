"""Turns a built mesh into a Blender mesh and exports it as GLB. The only module besides
render_preview.py that needs bpy.

Vertex data in the GLB:
    COLOR_0     linear RGB from the palette
    TEXCOORD_0  (animation part id, how far along the part: 0 at its joint, 1 at its end)
    TEXCOORD_1  R1: (y, z) of the part's joint, in metres
                R2: (ambient occlusion 0..1, plus 2 where the surface is glossy;
                     second weight: 0 above the knee, 1 below). R2 joints are shader uniforms.
A mesh with an "ao" array is written in the R2 layout.
"""

from __future__ import annotations

from pathlib import Path

import bpy
import numpy as np

from infantry_materials import PIVOTS

MATERIAL_NAME = "infantry_vertex_color"


def _to_blender(v: np.ndarray) -> np.ndarray:
    """Godot/glTF (+Y up, -Z forward) to Blender (+Z up, +Y forward); the exporter turns it back."""
    return np.stack([v[:, 0], -v[:, 2], v[:, 1]], axis=1)


def material() -> bpy.types.Material:
    mat = bpy.data.materials.get(MATERIAL_NAME)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(MATERIAL_NAME)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    attribute = nodes.new("ShaderNodeVertexColor")
    attribute.layer_name = "Col"
    mat.node_tree.links.new(attribute.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = 0.55
    return mat


def to_object(mesh: dict, name: str) -> bpy.types.Object:
    me = bpy.data.meshes.new(name)
    me.from_pydata(_to_blender(mesh["pos"]).tolist(), [], mesh["tris"].tolist())
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    colors = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgba = np.concatenate([mesh["col"], np.ones((len(mesh["col"]), 1))], axis=1)
    colors.data.foreach_set("color", rgba.ravel())
    me.color_attributes.active_color = colors
    me.color_attributes.render_color_index = 0
    # The exporter writes v as 1 - v, so the values are stored flipped to arrive unchanged.
    part_uv = np.stack([mesh["part"].astype(float), 1.0 - mesh["weight"]], axis=1)
    if "ao" in mesh:
        pivot_uv = np.stack([mesh["ao"] + 2.0 * mesh["gloss"], 1.0 - mesh["weight2"]], axis=1)
    else:
        pivots = np.array([PIVOTS[int(p)] for p in mesh["part"]])
        pivot_uv = np.stack([pivots[:, 0], 1.0 - pivots[:, 1]], axis=1)
    corner_vertex = np.zeros(len(me.loops), dtype=np.int64)
    me.loops.foreach_get("vertex_index", corner_vertex)
    for layer_name, values in (("UVMap", part_uv), ("UVPivot", pivot_uv)):
        layer = me.uv_layers.new(name=layer_name)
        layer.data.foreach_set("uv", values[corner_vertex].ravel())
    me.normals_split_custom_set_from_vertices(_to_blender(mesh["nrm"]).tolist())
    me.materials.append(material())
    me.validate()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def export(mesh: dict, path: Path) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = to_object(mesh, path.stem)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    wanted = {
        "filepath": str(path),
        "export_format": "GLB",
        "use_selection": True,
        "export_yup": True,
        "export_apply": False,
        "export_normals": True,
        "export_texcoords": True,
        "export_tangents": False,
        "export_materials": "EXPORT",
        "export_vertex_color": "ACTIVE",
        "export_all_vertex_colors": False,
        "export_animations": False,
        "export_skins": False,
        "export_morph": False,
        "export_cameras": False,
        "export_lights": False,
        "export_extras": False,
    }
    # Option names drift between Blender releases; pass only the ones this build knows.
    known = set(bpy.ops.export_scene.gltf.get_rna_type().properties.keys())
    bpy.ops.export_scene.gltf(**{k: v for k, v in wanted.items() if k in known})
