"""Prototype soldiers for the army shots: each run phase becomes ONE mesh, kept in a .blend cache.

  python army_proto.py [--lod preview|full] [--mode hold]      # rebuild from the current parts

Every face carries 'r5_class' (see CLASSES) so an ID render can tell helmet from cape from boots.
Materials lose their procedural grain: a soldier is 40 to 90 pixels tall, where it is only noise.
"""
from __future__ import annotations

import argparse
import inspect
import json
import time
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

HERE = Path(__file__).resolve().parent
OUT = HERE / "out" / "army"
CACHE = OUT / "cache"
PHASES = (0.0, 0.25, 0.5, 0.75)
CLASSES = ("other", "helmet", "stripe", "cape", "pack", "trousers", "boots", "upper_uniform", "gloves", "gold", "head", "gun", "cuff")


def cache_path(lod: str) -> Path:
    return CACHE / f"soldier_{lod}.blend"


def sources_newest() -> float:
    files = [HERE / "r5_main.py", *HERE.glob("bust/*.py"), *HERE.glob("parts5/*.py")]
    return max(f.stat().st_mtime for f in files)


def run_poses(mode: str = "hold") -> list:
    """Four phases of the run: parts5.poses.run_cycle when it exists, else the old run()."""
    try:
        from parts5 import poses as p5

        takes = len(inspect.signature(p5.run_cycle).parameters)
        return [p5.run_cycle(p, mode) if takes > 1 else p5.run_cycle(p) for p in PHASES]
    except (ImportError, AttributeError):
        from bust import poses as p3

        print("army_proto: parts5/poses.py run_cycle not there yet, using the old run()")
        return [p3.run(p) for p in PHASES]


def _segment_distance(points: np.ndarray, joints) -> np.ndarray:
    best = np.full(len(points), 1e9)
    for a, b in zip(joints[:-1], joints[1:]):
        a, b = np.array(a), np.array(b)
        ab = b - a
        t = np.clip((points - a) @ ab / max(ab @ ab, 1e-12), 0, 1)
        best = np.minimum(best, np.linalg.norm(points - (a + t[:, None] * ab), axis=1))
    return best


def _classify(part: str, names: list[str], slot: np.ndarray, centre: np.ndarray, rig) -> np.ndarray:
    """Class of each face from the part, the material name and, for blue cloth, the nearest limb."""
    index = {c: i for i, c in enumerate(CLASSES)}
    out = np.zeros(len(slot), np.float32)
    inverse = np.array(rig.torso.inverted())
    rest_z = centre @ inverse[2, :3] + inverse[2, 3]
    legs = np.minimum(*[_segment_distance(centre, rig.legs[s][:3]) for s in (1, -1)])
    arms = np.minimum(*[_segment_distance(centre, rig.arms[s][:3]) for s in (1, -1)])
    trousers = (rest_z < 0.335) & (legs < arms)
    for i, name in enumerate(names):
        n = name.lower()
        pick = slot == i
        if part == "gun":
            c = "gun"
        elif part == "cape":
            c = "cape"
        elif part == "hands":
            c = "gloves"
        elif part == "pack":
            c = "gold" if "gold" in n else "pack"
        elif part == "head":
            c = ("gold" if "gold" in n else "stripe" if "stripe" in n or "thread_soft" in n
                 else "helmet" if any(k in n for k in ("helmet", "housing")) else "head")
        elif part == "boots":
            c = "gold" if "gold" in n else "boots"
        elif "gold" in n:
            c = "gold"
        elif "cream" in n:
            c = "cuff"
        else:
            out[pick & trousers] = index["trousers"]
            out[pick & ~trousers] = index["upper_uniform"]
            continue
        out[pick] = index[c]
    if part == "boots":  # the cream trouser cuff may be delivered with the boots
        ankle = np.maximum(centre[:, 2], 0)
        cuff = np.array(["cream" in names[s].lower() for s in slot]) & (ankle > 0.12)
        out[cuff & (legs < 0.1)] = index["cuff"]
    return out


def _bake(obj, rig, graph) -> bpy.types.Object:
    """Modifiers applied, transform applied, faces classified."""
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
    mesh.transform(obj.matrix_world)
    if obj.matrix_world.determinant() < 0:
        mesh.flip_normals()
    n = len(mesh.polygons)
    if n:
        centre = np.empty(n * 3)
        mesh.polygons.foreach_get("center", centre)
        slot = np.empty(n, np.int32)
        mesh.polygons.foreach_get("material_index", slot)
        names = [m.name if m else "none" for m in mesh.materials] or ["none"]
        slot = np.clip(slot, 0, len(names) - 1)
        values = _classify(obj.get("part", ""), names, slot, centre.reshape(-1, 3), rig)
        mesh.attributes.new("r5_class", "FLOAT", "FACE").data.foreach_set("value", values)
    if mesh.uv_layers:  # one shared layer name, so join() does not leave the eyes without theirs
        layer = mesh.uv_layers.active or mesh.uv_layers[0]
        layer.name = "UVMap"
    out = bpy.data.objects.new(obj.name + "_baked", mesh)
    bpy.context.scene.collection.objects.link(out)
    return out


POINTS = 700_000


def _sample_points(mesh, cls: np.ndarray, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """Points spread evenly over the surface, with their class: what army_measure splats."""
    n = len(mesh.loop_triangles)
    tri, poly, area = np.empty(n * 3, np.int32), np.empty(n, np.int32), np.empty(n, np.float32)
    mesh.loop_triangles.foreach_get("vertices", tri)
    mesh.loop_triangles.foreach_get("polygon_index", poly)
    mesh.loop_triangles.foreach_get("area", area)
    co = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", co)
    corners = co.reshape(-1, 3)[tri.reshape(-1, 3)]
    rng = np.random.default_rng(seed)
    pick = np.searchsorted(np.cumsum(area, dtype=np.float64) / area.sum(dtype=np.float64), rng.random(POINTS)).clip(0, n - 1)
    a, b = rng.random((2, POINTS))
    flip = a + b > 1
    a[flip], b[flip] = 1 - a[flip], 1 - b[flip]
    c = corners[pick]
    pts = c[:, 0] + (c[:, 1] - c[:, 0]) * a[:, None] + (c[:, 2] - c[:, 0]) * b[:, None]
    return pts.astype(np.float32), cls[poly[pick]].astype(np.int8)


def _plain_materials() -> None:
    """Cuts the procedural grain (noise, weave, voronoi, bump) and the subsurface light."""
    for mat in bpy.data.materials:
        if not mat.use_nodes or "Principled BSDF" not in mat.node_tree.nodes:
            continue
        tree, node = mat.node_tree, mat.node_tree.nodes["Principled BSDF"]
        node.inputs["Subsurface Weight"].default_value = 0.0
        for key in ("Roughness", "Normal", "Coat Normal", "Base Color"):
            sock = node.inputs.get(key)
            if sock is None or not sock.is_linked:
                continue
            src = sock.links[0].from_node
            if key == "Base Color":
                if src.type != "HUE_SAT":
                    continue  # eye picture, blush
                colour = tuple(src.inputs["Color"].default_value)
                tree.links.remove(sock.links[0])
                sock.default_value = colour
            else:
                tree.links.remove(sock.links[0])
        used, todo = set(), [n for n in tree.nodes if n.type == "OUTPUT_MATERIAL"]
        while todo:
            n = todo.pop()
            if n in used:
                continue
            used.add(n)
            todo += [l.from_node for i in n.inputs for l in i.links]
        for n in [n for n in tree.nodes if n not in used]:
            tree.nodes.remove(n)


def build_cache(lod: str = "preview", mode: str = "hold") -> dict:
    import r5_main
    from bust import figure
    from bust.rig import solve

    CACHE.mkdir(parents=True, exist_ok=True)
    figure.clear_scene()
    t0 = time.time()
    newest = sources_newest()
    mats = r5_main.materials(False, CACHE)
    stats = {"lod": lod, "mode": mode, "source_mtime": newest, "variants": []}
    joined, points = [], {}
    for i, pose in enumerate(run_poses(mode)):
        rig = solve(pose)
        parts = r5_main.build(pose, mats)
        full = figure.count(parts)[0]
        if lod == "preview":
            for obj in parts:
                for mod in obj.modifiers:
                    if mod.type == "SUBSURF":
                        mod.levels = max(mod.levels - 1, 0)
        bpy.context.view_layer.update()
        graph = bpy.context.evaluated_depsgraph_get()
        baked = [_bake(o, rig, graph) for o in parts if o.type in ("MESH", "CURVE")]
        baked = [b for b in baked if len(b.data.polygons)]
        for obj in parts:
            bpy.data.objects.remove(obj, do_unlink=True)
        for obj in bpy.context.scene.objects:
            obj.select_set(obj in baked)
        bpy.context.view_layer.objects.active = baked[0]
        with bpy.context.temp_override(active_object=baked[0], selected_editable_objects=baked, selected_objects=baked):
            bpy.ops.object.join()
        obj = baked[0]
        obj.name = obj.data.name = f"ArmySoldier_{i}"
        obj.data.calc_loop_triangles()
        cls = np.empty(len(obj.data.polygons), np.float32)
        obj.data.attributes["r5_class"].data.foreach_get("value", cls)
        co = np.empty(len(obj.data.vertices) * 3)
        obj.data.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        stats["variants"].append({
            "phase": PHASES[i], "triangles": len(obj.data.loop_triangles), "triangles_full": full,
            "vertices": len(obj.data.vertices), "bounds": [co.min(0).round(4).tolist(), co.max(0).round(4).tolist()],
            "area": float(sum(t.area for t in obj.data.loop_triangles)),
            "faces_per_class": {c: int((cls == k).sum()) for k, c in enumerate(CLASSES)}})
        print(f"variant {i}: {len(obj.data.loop_triangles)} triangles (full {full})", flush=True)
        points[f"co{i}"], points[f"cls{i}"] = _sample_points(obj.data, cls, i)
        joined.append(obj)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    _plain_materials()
    for image in bpy.data.images:
        if image.filepath and not image.packed_file and image.users:
            image.pack()
    path = cache_path(lod)
    bpy.data.libraries.write(str(path), {o.data for o in joined}, fake_user=True, compress=False)
    np.savez(path.with_suffix(".npz"), **points)
    stats["seconds"] = round(time.time() - t0, 1)
    path.with_suffix(".json").write_text(json.dumps(stats, indent=1))
    print(f"cache {path} in {stats['seconds']} s, {path.stat().st_size / 1e6:.0f} MB")
    return stats


def load_points(lod: str = "preview") -> list:
    """(positions, classes) of each variant's surface points, Blender axes, model scale 1."""
    data = np.load(cache_path(lod).with_suffix(".npz"))
    return [(data[f"co{i}"], data[f"cls{i}"]) for i in range(len(PHASES))]


def load(lod: str = "preview") -> tuple[list, dict]:
    """The four shared meshes and their stats. Call in a scene that already is the shot's scene."""
    path = cache_path(lod)
    stats = json.loads(path.with_suffix(".json").read_text())
    if stats["source_mtime"] + 1 < sources_newest():
        print(f"WARNING: {path.name} is older than the part modules; rebuild: python army_proto.py --lod {lod}")
    with bpy.data.libraries.load(str(path), link=False) as (src, dst):
        dst.meshes = [m for m in sorted(src.meshes) if m.startswith("ArmySoldier_")]
    return list(dst.meshes), stats


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--lod", default="preview", choices=["preview", "full"])
    ap.add_argument("--mode", default="hold")
    a = ap.parse_args()
    build_cache(a.lod, a.mode)
