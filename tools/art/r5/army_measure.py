"""What each soldier still shows inside the formation.

Default ("splat"): points spread evenly over each prototype's surface go through the same camera into
a z-buffer of the picture's size, soldier by soldier. Only points near a pixel's centre count, so a
pixel belongs to a soldier when its centre does, as in a 1-sample render. The soldier's own pixels before
the merge are its true unoccluded size at its own place in the picture, not an estimate.

Check ("cycles"): one emission render (1 sample, no denoising, no pixel filter) writes the soldier's
index and the face's class into a float EXR; the unoccluded sizes come from rendering soldiers
whose screen boxes never overlap together, group by group. Slower; used to confirm the splat.
"""
from __future__ import annotations

from pathlib import Path

import bpy
import numpy as np

from army_proto import CLASSES


def _id_material():
    m = bpy.data.materials.get("ArmyID")
    if m:
        return m
    m = bpy.data.materials.new("ArmyID")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    info, attr, comb, emit, out = (t.nodes.new(k) for k in ("ShaderNodeObjectInfo", "ShaderNodeAttribute", "ShaderNodeCombineColor", "ShaderNodeEmission", "ShaderNodeOutputMaterial"))
    attr.attribute_name = "r5_class"
    link = t.links.new
    link(info.outputs["Object Index"], comb.inputs[0])
    link(attr.outputs["Fac"], comb.inputs[1])
    comb.inputs[2].default_value = 1.0
    link(comb.outputs[0], emit.inputs[0])
    link(emit.outputs[0], out.inputs[0])
    return m


class IdPass:
    """Switches the scene to ID rendering and back."""

    def __init__(self, soldiers: list, tmp: Path) -> None:
        self.soldiers, self.tmp = soldiers, tmp

    def __enter__(self):
        s = bpy.context.scene
        c, r, im = s.cycles, s.render, s.render.image_settings
        self.saved = [(o, k, getattr(o, k)) for o, k in (
            (c, "samples"), (c, "use_denoising"), (c, "pixel_filter_type"), (c, "filter_width"), (c, "use_adaptive_sampling"), (c, "max_bounces"),
            (im, "file_format"), (im, "color_mode"), (im, "color_depth"), (r, "film_transparent"), (r, "filepath"), (c, "sample_clamp_direct"), (c, "sample_clamp_indirect"))]
        self.hidden = [o for o in s.objects if o.get("env") and not o.hide_render]
        for o in self.hidden:
            o.hide_render = True
        c.samples, c.use_denoising, c.use_adaptive_sampling, c.max_bounces = 1, False, False, 0
        c.pixel_filter_type, c.filter_width = "BOX", 0.01
        c.sample_clamp_direct = c.sample_clamp_indirect = 0.0
        im.file_format, im.color_mode, im.color_depth = "OPEN_EXR", "RGB", "32"
        r.film_transparent = True  # the sky counts as 0 in the blue channel
        bpy.context.view_layer.material_override = _id_material()
        return self

    def __exit__(self, *_):
        bpy.context.view_layer.material_override = None
        for o in self.hidden:
            o.hide_render = False
        for o in self.soldiers:
            o.hide_render = False
        im = bpy.context.scene.render.image_settings
        im.file_format = "PNG"
        for o, k, v in self.saved:
            setattr(o, k, v)

    def render(self) -> tuple[np.ndarray, np.ndarray]:
        """(soldier index or -1, class) per pixel, top row first."""
        path = self.tmp.with_suffix(".exr")
        bpy.context.scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        image = bpy.data.images.load(str(path))
        image.colorspace_settings.name = "Non-Color"
        w, h = image.size
        px = np.empty(w * h * image.channels, np.float32)
        image.pixels.foreach_get(px)
        bpy.data.images.remove(image)
        path.unlink()
        px = px.reshape(h, w, -1)[::-1]
        inside = px[..., 2] > 0.5
        return np.where(inside, np.rint(px[..., 0]).astype(int) - 1, -1), np.where(inside, np.rint(px[..., 1]).astype(int), -1)


def _boxes(camera, placed, bounds, scale) -> np.ndarray:
    """Screen boxes (x0, y0, x1, y1) of the soldiers' bounding boxes, a pixel wider."""
    out = []
    for (x, z), variant in placed:
        lo, hi = bounds[variant]
        corners = [(x - bx * scale, bz * scale, z + by * scale) for bx in (lo[0], hi[0]) for by in (lo[1], hi[1]) for bz in (lo[2], hi[2])]
        p = camera.project(corners)
        out.append((p[:, 0].min() - 1, p[:, 1].min() - 1, p[:, 0].max() + 1, p[:, 1].max() + 1))
    return np.array(out)


def _groups(boxes: np.ndarray) -> list[list[int]]:
    groups: list[list[int]] = []
    for i, b in enumerate(boxes):
        for grp in groups:
            o = boxes[grp]
            if not np.any((o[:, 0] < b[2]) & (o[:, 2] > b[0]) & (o[:, 1] < b[3]) & (o[:, 3] > b[1])):
                grp.append(i)
                break
        else:
            groups.append([i])
    return groups


def _spread(v: np.ndarray) -> dict:
    return {"mean": round(float(v.mean()), 3), "median": round(float(np.median(v)), 3), "min": round(float(v.min()), 3), "p10": round(float(np.percentile(v, 10)), 3)}


def _cycles(soldiers: list, camera, placed, bounds, scale: float, tmp: Path):
    n, k = len(soldiers), len(CLASSES)
    alone = np.zeros((n, k))
    with IdPass(soldiers, tmp) as ids:
        who, cls = ids.render()
        for grp in _groups(_boxes(camera, placed, bounds, scale)):
            members = set(grp)
            for i, o in enumerate(soldiers):
                o.hide_render = i not in members
            w, c = ids.render()
            ok = w >= 0
            alone += np.bincount(w[ok] * k + c[ok], minlength=n * k).reshape(n, k)
    return who.ravel(), cls.ravel(), alone


CENTRE = 0.2  # half size, in pixels, of the spot around a pixel centre that points must hit
HITS = 14  # wanted points per spot on a surface seen face on


def _splat(points: list, areas: list, camera, placed, scale: float):
    w, h = camera.size
    n = len(placed)
    depth = np.full(w * h, np.inf, np.float32)
    who, cls = np.full(w * h, -1, np.int32), np.full(w * h, -1, np.int8)
    tall, wide = np.zeros(n), np.zeros(n)
    alone = np.zeros((n, len(CLASSES)))
    # Blender point (bx, by, bz) is game (-bx, bz, by); the camera axes are turned once per variant.
    axes = np.stack([camera.right, camera.up, camera.back], axis=1)
    # As many points as the largest soldier in the picture needs, no more.
    near = -max(((np.array([x, 0.0, z]) - camera.origin) @ camera.back) for (x, z), _ in placed) - 0.5
    per_metre = w * scale / (2 * near * camera.tan_x)
    points = [(co[:k], cl[:k]) for (co, cl), a in zip(points, areas) for k in (int(HITS * a * per_metre**2 / (4 * CENTRE**2)),)]
    local = [(np.stack([-co[:, 0], co[:, 2], co[:, 1]], axis=1) * scale @ axes).astype(np.float32) for co, _ in points]
    for i, ((x, z), v) in enumerate(placed):
        p = local[v] + ((np.array([x, 0.0, z]) - camera.origin) @ axes).astype(np.float32)
        d = -p[:, 2]
        fx = (p[:, 0] / (d * camera.tan_x) + 1) * 0.5 * w
        fy = (1 - p[:, 1] / (d * camera.tan_y)) * 0.5 * h
        px, py = np.floor(fx).astype(np.int64), np.floor(fy).astype(np.int64)
        ok = (np.abs(fx - px - 0.5) < CENTRE) & (np.abs(fy - py - 0.5) < CENTRE) & (px >= 0) & (px < w) & (py >= 0) & (py < h)
        pix, d, c = (py * w + px)[ok], d[ok], points[v][1][ok]
        order = np.argsort(-d)  # the nearest point of a pixel is written last and stays
        pix, d, c = pix[order], d[order], c[order]
        last = np.full(w * h, -1, np.int64) if i == 0 else last
        last[pix] = np.arange(len(pix))
        own = np.unique(pix)
        k = last[own]
        alone[i] = np.bincount(c[k], minlength=len(CLASSES))
        if len(own):
            tall[i], wide[i] = np.ptp(own // w) + 1, np.ptp(own % w) + 1
        front = d[k] < depth[own]
        own, k = own[front], k[front]
        depth[own], who[own], cls[own] = d[k], i, c[k]
    return who, cls, alone, tall, wide


HELMET = (CLASSES.index("helmet"), CLASSES.index("stripe"))
METHODS = {"splat": "z-buffer of surface points at pixel centres; unoccluded pixels are each soldier's own pixels at its own place, counted before the merge",
           "cycles": "emission ID render without denoising; unoccluded pixels from rendering non-overlapping groups alone"}


def visibility(points: list, areas: list, soldiers: list, camera, placed, bounds, scale: float, tmp: Path, method: str = "splat") -> dict:
    n = len(placed)
    if method == "splat":
        who, cls, by_class, tall, wide = _splat(points, areas, camera, placed, scale)
    else:
        who, cls, by_class = _cycles(soldiers, camera, placed, bounds, scale, tmp)
        tall = wide = None
    alone, alone_helmet = by_class.sum(axis=1), by_class[:, HELMET].sum(axis=1)
    ok = who >= 0
    seen = np.bincount(who[ok], minlength=n)
    seen_helmet = np.bincount(who[ok & np.isin(cls, HELMET)], minlength=n)
    share, share_helmet = seen / np.maximum(alone, 1), seen_helmet / np.maximum(alone_helmet, 1)
    counts = np.bincount(cls[ok], minlength=len(CLASSES)) / max(ok.sum(), 1)
    z = np.array([p[0][1] for p in placed])
    third = np.digitize(z, np.linspace(z.min(), z.max() + 1e-6, 4)[1:3])
    rows, parts = {}, {}
    for c in ("cape", "pack", "trousers", "boots"):  # of the cape a soldier would show alone, how much is left in the crowd
        k = CLASSES.index(c)
        seen_c = np.bincount(who[ok & (cls == k)], minlength=n)
        parts[c] = {"visible_share": round(float(seen_c.sum() / max(by_class[:, k].sum(), 1)), 3), "pixels_per_soldier": round(float(seen_c.mean()), 1)}
    if tall is not None:
        middle = z[np.argmin(np.abs(z - (z.min() + z.max()) / 2))]
        for key, at in (("front", z.min()), ("middle", middle), ("rear", z.max())):
            pick = np.isclose(z, at)
            rows[key] = {"height": round(float(tall[pick].mean()), 1), "width": round(float(wide[pick].mean()), 1)}
    return {
        "method": METHODS[method] + "; soldiers only (gates, walls and robots left out)",
        "visible_share": _spread(share), "visible_share_helmet": _spread(share_helmet),
        "visible_share_by_third_front_middle_rear": [round(float(share[third == k].mean()), 3) if (third == k).any() else None for k in range(3)],
        "soldiers_under_25_percent": int((share < 0.25).sum()), "soldiers_under_10_percent": int((share < 0.10).sum()),
        "army_share_of_screen": round(float(ok.sum() / ok.size), 4),
        "class_share_of_army_pixels": {c: round(float(counts[k]), 4) for k, c in enumerate(CLASSES)},
        "silhouette_px": rows, "parts": parts,
        "unoccluded_pixels_mean": round(float(alone.mean()), 1),
        "per_soldier_visible_share": [round(float(v), 3) for v in share],
    }


def screen_heights(points: list, camera, depth: float, scale: float) -> dict:
    """Height in pixels of a soldier's silhouette, helmet to lowest boot, at the front, middle and rear
    of a formation `depth` metres deep: the mean of the run phases, projected without rounding to
    pixels. Give the real formation's depth, and the number does not depend on who is drawn."""
    out = {}
    for name, z in (("front", 0.0), ("middle", depth / 2), ("rear", depth)):
        tall = []
        for co, _ in points:
            c = co[::10] * scale
            y = camera.project(np.stack([-c[:, 0], c[:, 2], c[:, 1] + z], axis=1))[:, 1]
            tall.append(float(np.ptp(y)))
        feet = camera.project([(0, 0, z)])[0, 1]
        out[name] = {"z": round(float(z), 3), "height_px": round(float(np.mean(tall)), 1), "height_share_of_screen": round(float(np.mean(tall) / camera.size[1]), 4),
                     "feet_y_share": round(float(feet / camera.size[1]), 4)}
    return out
