"""Writes the two GLB files of the game and the statistics beside them, and reads them back.

  export.dress(low, arm, textures)     the baked material and the armature on a mesh from lowpoly.build()
  export.write(low, arm, path)         one armature, one mesh, one material, ten clips, three embedded textures
  export.statistics({lod: path}, lows) what infantry_r5_stats.json holds
"""

from __future__ import annotations

from pathlib import Path

import bpy
import numpy as np

from . import rig_build
from . import skeleton as sk
from .glb_read import Glb
from .lowpoly_fit import PARTS


def material(name: str, textures: dict):
    """Principled, wired so that the exporter passes the three files on untouched. textures: bake_maps.save()'s paths."""
    made = bpy.data.materials.new(name)
    made.use_nodes = True
    made.use_backface_culling = True
    tree = made.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")

    def picture(kind: str, colour: bool):
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(textures[kind]))
        node.image.colorspace_settings.name = "sRGB" if colour else "Non-Color"
        node.image.pack()
        node.image.filepath_raw = f"//{kind}.png"  # the picture's name in the GLB; Godot takes it out as <model>_<kind>.png
        return node.outputs["Color"]

    tree.links.new(picture("base", True), shader.inputs["Base Color"])
    bump = tree.nodes.new("ShaderNodeNormalMap")
    bump.uv_map = "UVMap"
    tree.links.new(picture("normal", False), bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    parts = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(picture("orm", False), parts.inputs["Color"])
    tree.links.new(parts.outputs["Green"], shader.inputs["Roughness"])
    tree.links.new(parts.outputs["Blue"], shader.inputs["Metallic"])
    # The exporter looks for occlusion in a node group of this name; Blender's own shader has no such input.
    group = bpy.data.node_groups.get("glTF Material Output") or bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
    if not group.interface.items_tree:
        group.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    holder = tree.nodes.new("ShaderNodeGroup")
    holder.node_tree = group
    tree.links.new(parts.outputs["Red"], holder.inputs["Occlusion"])
    return made


def dress(low, arm, textures: dict) -> None:
    for old in [m for m in low.data.materials if m]:
        bpy.data.materials.remove(old)
    low.data.materials.clear()
    low.data.materials.append(material(low.name, textures))
    low.parent = arm
    low.modifiers.new("Armature", "ARMATURE").object = arm


def write(low, arm, path: Path) -> None:
    rig_build.export(arm, [low], Path(path))


def muzzle(low) -> list:
    """The middle of the gun's front ring in the rest pose, GLB axes (Y up, facing +Z)."""
    ids, corners = np.empty(len(low.data.polygons), np.int32), np.empty(len(low.data.loops), np.int32)
    low.data.attributes["part_id"].data.foreach_get("value", ids)
    low.data.loops.foreach_get("vertex_index", corners)
    co = np.empty(len(low.data.vertices) * 3)
    low.data.vertices.foreach_get("co", co)
    gun = co.reshape(-1, 3)[np.unique(corners.reshape(-1, 3)[ids == PARTS.index("gun")])]
    m = np.asarray(sk.rest().gun)
    own = (gun - m[:3, 3]) @ m[:3, :3]  # the barrel points along -Y of the gun's own axes
    ring = own[own[:, 1] < own[:, 1].min() + 0.003]
    x, y, z = m[:3, :3] @ ((ring.min(0) + ring.max(0)) / 2) + m[:3, 3]
    return [round(float(v), 5) for v in (x, z, -y)]


def read_back(path: Path) -> dict:
    """What the file really holds, and every rule of the contract it breaks."""
    glb = Glb(path)
    doc, faults = glb.doc, []
    prims = [p for m in doc["meshes"] for p in m["primitives"]]
    at = prims[0]["attributes"]
    index, place = doc["accessors"][prims[0]["indices"]], doc["accessors"][at["POSITION"]]
    weight, normal = glb.array(at["WEIGHTS_0"]), glb.array(at["NORMAL"])

    def rule(ok: bool, text: str) -> None:
        if not ok:
            faults.append(text)

    rule(len(prims) == 1 and len(doc["materials"]) == 1 and len(doc["skins"]) == 1, "one mesh, one material, one skin")
    rule(sorted(glb.joints) == sorted(sk.BONES), "the skeleton's bones")
    rule(sorted(glb.clips) == sorted(rig_build.clips.CLIPS), "the ten clips")
    rule("WEIGHTS_1" not in at and int((weight > 0.0).sum(1).max()) <= 2, "two weights per vertex")
    rule(bool(np.allclose(weight.sum(1), 1.0, atol=1e-3)), "weights add up to one")
    rule(bool(np.allclose(np.linalg.norm(normal, axis=1), 1.0, atol=1e-3)), "unit normals")
    rule(sorted(i["name"] for i in doc["images"]) == ["base", "normal", "orm"], "images base, normal, orm")
    look = doc["materials"][0]
    pbr = look["pbrMetallicRoughness"]
    rule(look.get("occlusionTexture", {}).get("index", -1) == pbr["metallicRoughnessTexture"]["index"], "occlusion shares the ORM picture")
    rule("normalTexture" in look and "baseColorTexture" in pbr, "base and normal textures")
    low, high = np.array(place["min"]), np.array(place["max"])
    return {"triangles": index["count"] // 3, "vertices": place["count"], "bytes": Path(path).stat().st_size,
            "height": round(float(high[1] - low[1]), 4), "bounds": [low.round(4).tolist(), high.round(4).tolist()], "faults": faults}


def statistics(files: dict, lows: dict, size: int) -> dict:
    """files, lows: lod -> GLB path, mesh object."""
    out, lods = rig_build.stats(), {lod: read_back(path) for lod, path in files.items()}
    out["muzzle"] = {"bone": "weapon", "point": muzzle(lows["standard"])}
    return {"height": lods["standard"]["height"], "texture_size": size, "lods": lods, **out}
