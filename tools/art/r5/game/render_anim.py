"""Pictures of the animated soldier: quick contact sheets for review, and clips as PNG frames or MP4.

  python game/render_anim.py --blend rig.blend --clips Run,RunShoot --views sideL,back,front,game --sheet out.jpg
  python game/render_anim.py --blend rig.blend --clips RunShoot --views game --mp4 --out folder [--loops 3]
  python game/render_anim.py --blend rig.blend --clips RunShoot --views front,sideL,back,game --cycles 16 --threads 2 --out folder

EEVEE does not start without a GPU here and Workbench needs minutes for two million triangles, so the default is a
point renderer: the subdivided model has a point every 1 to 3 mm, which is closer than the pixels of a review picture.
It draws a frame in about half a second. --cycles N path-traces the same scene with its real materials instead,
with all views in one film.
The ground's ticks move at the clip's own treadmill speed: a planted foot has to stay between two ticks.
"""

from __future__ import annotations

import argparse
import math
import subprocess
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from game import skeleton as sk  # noqa: E402
from game import weights  # noqa: E402

# azimuth 0 looks at the face, 90 at the character's left side, 180 at the back; then elevation.
VIEWS = {"front": (0, 4), "sideL": (90, 4), "side": (270, 4), "back": (180, 6), "game": (180, 32), "q45": (40, 12),
         "back45": (145, 14), "back45r": (215, 14), "top": (180, 70)}
CENTRE, SPAN = (0.0, 0.0, 0.42), 1.08
SUN = np.array([-0.45, -0.35, 0.82])
FILL = np.array([0.5, 0.75, 0.45])
BACK = np.array([222.0, 220.0, 214.0])
FLOOR = np.array([196.0, 192.0, 182.0])


class Cloud:
    """The bind-pose soldier as points with normals, colours and skin weights."""

    def __init__(self, objects: list) -> None:
        graph = bpy.context.evaluated_depsgraph_get()
        rows = [self._grab(obj, graph) for obj in objects]
        self.co, self.normal, self.color, self.bones, self.weight = (np.concatenate(c) for c in zip(*rows))

    @staticmethod
    def _grab(obj, graph) -> tuple:
        shell = obj.evaluated_get(graph)
        mesh = shell.to_mesh()
        n = len(mesh.vertices)
        co, normal = np.empty(n * 3), np.empty(n * 3)
        mesh.vertices.foreach_get("co", co)
        mesh.vertices.foreach_get("normal", normal)
        m = np.array(obj.matrix_world)
        co = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
        normal = normal.reshape(-1, 3) @ m[:3, :3].T
        color = _colors(mesh, [slot.material for slot in obj.material_slots])
        shell.to_mesh_clear()
        return co, normal, color, *weights.at(weights.part_of(obj.name), co)

    def thin(self, step: float) -> "Cloud":
        """One point per cell of step metres and side of the surface: enough for a small picture and much faster."""
        side = (self.normal > 0).astype(np.int64) @ [1, 2, 4]
        cell = np.floor(self.co / step).astype(np.int64) + 2000
        keys = ((cell[:, 0] * 4096 + cell[:, 1]) * 4096 + cell[:, 2]) * 8 + side + self.bones[:, 0] * (1 << 40)
        keep = np.unique(keys, return_index=True)[1]
        out = object.__new__(Cloud)
        for name, value in vars(self).items():
            setattr(out, name, value[keep])
        return out

    def posed(self, posed: dict) -> tuple[np.ndarray, np.ndarray]:
        m = np.array([posed[b] for b in sk.BONES])[:, :3]
        p = np.c_[self.co, np.ones(len(self.co))]
        out, normal = np.zeros_like(self.co), np.zeros_like(self.co)
        for k in range(2):
            for b in np.unique(self.bones[:, k]):
                pick = np.where((self.bones[:, k] == b) & (self.weight[:, k] > 0.0))[0]
                share = self.weight[pick, k : k + 1]
                out[pick] += p[pick] @ m[b].T * share
                normal[pick] += self.normal[pick] @ m[b][:, :3].T * share
        return out, normal / np.maximum(np.linalg.norm(normal, axis=1), 1e-9)[:, None]


def _base(material) -> np.ndarray:
    node = material.node_tree.nodes.get("Principled BSDF") if material and material.node_tree else None
    return np.array(node.inputs["Base Color"].default_value[:3]) if node else np.array([0.5, 0.5, 0.5])


def _colors(mesh, materials: list) -> np.ndarray:
    """Linear base colour per vertex; the eyes read theirs from their texture."""
    color = np.tile(_base(materials[0] if materials else None), (len(mesh.vertices), 1))
    loops = np.empty(len(mesh.loops), int)
    mesh.loops.foreach_get("vertex_index", loops)
    slots, sizes = np.empty(len(mesh.polygons), int), np.empty(len(mesh.polygons), int)
    mesh.polygons.foreach_get("material_index", slots)
    mesh.polygons.foreach_get("loop_total", sizes)
    corner = np.repeat(slots, sizes)
    for i, material in enumerate(materials):
        color[loops[corner == i]] = _base(material)
        image = next((n.image for n in material.node_tree.nodes if n.type == "TEX_IMAGE" and n.image), None) if material and material.node_tree else None
        if image is None or not mesh.uv_layers:
            continue
        uv = np.empty(len(mesh.loops) * 2)
        mesh.uv_layers.active.data.foreach_get("uv", uv)
        w, h = image.size
        pixels = np.array(image.pixels[:]).reshape(h, w, -1)[:, :, :3]
        xy = np.clip(uv.reshape(-1, 2) % 1.0 * [w, h], 0, [w - 1, h - 1]).astype(int)
        color[loops] = np.where(pixels <= 0.04045, pixels / 12.92, ((pixels + 0.055) / 1.055) ** 2.4)[xy[:, 1], xy[:, 0]]
    return color


def _axes(view: str) -> tuple:
    a, e = (math.radians(v) for v in VIEWS[view])
    toward = np.array([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])
    right = np.array([math.cos(a), math.sin(a), 0.0])
    return right, np.cross(toward, right), toward


def _ground(view: str, size: int, scroll: float, shade: bool = True) -> np.ndarray:
    """Backdrop with a floor whose ticks have moved by scroll metres to the rear (+Y). shade: a blob for want of a shadow."""
    right, up, toward = _axes(view)
    s = ((np.arange(size) + 0.5) / size - 0.5) * SPAN
    x, y = np.meshgrid(s, -s)
    image = np.tile(BACK, (size, size, 1))
    eye = np.asarray(CENTRE) + x[..., None] * right + y[..., None] * up
    t = eye[..., 2] / max(toward[2], 1e-6)
    spot = eye - t[..., None] * toward
    inside = (np.abs(spot[..., 0]) < 0.40) & (np.abs(spot[..., 1]) < 0.42)
    line = ((spot[..., 1] - scroll) / 0.10 % 1.0) < 0.08
    image[inside] = FLOOR
    image[inside & line] = FLOOR * 0.72
    if shade:
        image[inside & (np.hypot(spot[..., 0], spot[..., 1] * 0.9) < 0.15)] *= 0.86
    return image


def draw(cloud: Cloud, posed: dict, view: str, size: int = 300, scroll: float = 0.0) -> np.ndarray:
    """One picture as uint8 RGB. Points are drawn far to near as small squares at twice the size, then averaged."""
    co, normal = cloud.posed(posed)
    right, up, toward = _axes(view)
    big, unit = size * 2, size * 2 / SPAN
    facing = normal @ toward
    pick = np.where(facing > -0.12)[0]
    co, normal = co[pick] - CENTRE, normal[pick]
    light = 0.36 + 0.62 * np.clip(normal @ SUN, 0, 1) + 0.24 * np.clip(normal @ FILL, 0, 1)
    light *= 0.70 + 0.30 * np.clip(facing[pick], 0, 1) ** 0.5
    rgb = np.clip(cloud.color[pick] * light[:, None], 0, 1) ** (1 / 2.2) * 255.0
    depth = co @ toward
    order = np.argsort(depth, kind="stable")
    x = ((co @ right) * unit + size).astype(int)[order]
    y = (size - (co @ up) * unit).astype(int)[order]
    image = np.repeat(np.repeat(_ground(view, size, scroll), 2, 0), 2, 1).reshape(-1, 3)
    near = np.full(big * big, -9.0)
    depth, rgb = depth[order], rgb[order]
    radius = max(1, round(0.0018 * unit))
    for dx in range(-radius, radius + 1):
        for dy in range(-radius, radius + 1):
            px, py = x + dx, y + dy
            ok = np.where((px >= 0) & (py >= 0) & (px < big) & (py < big))[0]
            cell = py[ok] * big + px[ok]
            # Later writes win, and the points come far to near.
            top = np.full(big * big, -1)
            top[cell] = ok
            hit = np.where(top >= 0)[0]
            hit = hit[depth[top[hit]] > near[hit]]
            near[hit], image[hit] = depth[top[hit]], rgb[top[hit]]
    return image.reshape(size, 2, size, 2, 3).mean((1, 3)).astype(np.uint8)


def sheet(cloud: Cloud, name: str, views: list, count: int, size: int) -> np.ndarray:
    """One row per view, count frames spread over the clip."""
    from game import clips

    clip, posed = clips.CLIPS[name], clips.deltas(name)
    last = clip.frames - (clip.frames / count if clip.loop else 0)
    keys = [int(round(k)) for k in np.linspace(0, last, count)]
    rows = [np.concatenate([draw(cloud, posed[k], v, size, clip.speed * k / sk.FPS) for k in keys], 1) for v in views]
    return np.concatenate(rows, 0)


def film(cloud: Cloud, name: str, view: str, out: Path, size: int, loops: int) -> None:
    from PIL import Image

    from game import clips

    clip, posed = clips.CLIPS[name], clips.deltas(name)
    keys = list(range(clip.frames if clip.loop else clip.frames + 1))
    with tempfile.TemporaryDirectory(dir=out.parent) as work:
        for k in keys:
            Image.fromarray(draw(cloud, posed[k], view, size, clip.speed * k / sk.FPS)).save(f"{work}/{k:04d}.png")
        encode(work, out, loops)


FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
MADE = "Blender 離線算圖（高模，不是遊戲畫面）"
CLIP_NAMES = {"Idle": "待機", "Run": "跑步", "Shoot": "站立射擊", "RunShoot": "跑步射擊", "Hit": "受擊", "Defeat": "倒下",
              "Aim": "瞄準", "AimKick": "瞄準後座", "RunAim": "跑步瞄準", "RunAimKick": "跑步瞄準後座"}
VIEW_NAMES = {"front": "正面", "sideL": "左側面", "side": "右側面", "back": "正後方", "game": "遊戲鏡頭角度", "q45": "左前方", "q45r": "右前方",
              "back45": "左後方", "back45r": "右後方", "top": "俯視"}


class Studio:
    """The open rig file path-traced with the materials and lamps of the approved pictures. The scene stays loaded, so after
    the first picture only the soldier's new pose has to be prepared."""

    def __init__(self, size: tuple, samples: int, threads: int = 0) -> None:
        from bust import studio

        self.arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
        for obj in bpy.data.objects:
            obj.hide_render = obj is self.arm or obj.name.startswith("infantry_r5_")
        studio.setup(samples=samples, size=size, lighting="R5")
        render = bpy.context.scene.render
        render.threads_mode, render.threads = ("FIXED", threads) if threads else ("AUTO", 1)
        self.studio, self.size, self.cameras = studio, size, {}

    def shoot(self, view: str | tuple, path: Path):
        """RGBA picture with only the soldier and his shadow. view: a name, or (azimuth, elevation, target, metres across)."""
        from PIL import Image

        if view not in self.cameras:
            az, el, target, span = view if isinstance(view, tuple) else (*VIEWS[view], CENTRE, SPAN)
            self.cameras[view] = self.studio.camera(az, el, target=target, ortho=span)
        scene = bpy.context.scene
        scene.camera, scene.render.filepath = self.cameras[view], str(path)
        bpy.ops.render.render(write_still=True)
        return Image.open(path).convert("RGBA")


def trace(name: str, views: list, out: Path, size: int, samples: int, loops: int, threads: int, only: int = -1) -> None:
    """A clip as a film with the views in a grid (and all its frames on one page), or with only its picture as PNG. The frames stay in a folder beside
    the film, so a stopped run goes on where it was."""
    from PIL import Image

    from game import clips

    clip, posed = clips.CLIPS[name], clips.deltas(name)
    work = out.with_suffix("")
    work.mkdir(parents=True, exist_ok=True)
    booth = None
    for k in [only] if only >= 0 else range(clip.frames if clip.loop else clip.frames + 1):
        page = work / f"{k:04d}.png"
        if page.exists() and only < 0:
            continue
        booth = booth or Studio((size, size), samples, threads)
        sk.set_pose(booth.arm, posed[k])
        cells = []
        for view in views:
            soldier = booth.shoot(view, work / "cell.png")
            floor = Image.fromarray(_ground(view, size * 2, clip.speed * k / sk.FPS, False).astype(np.uint8)).resize((size, size), Image.LANCZOS)
            cells.append(Image.alpha_composite(floor.convert("RGBA"), soldier).convert("RGB"))
        done = _grid(name, views, cells, size)
        done.save(out.with_suffix(".png") if only >= 0 else page)
        print(f"traced {name} {k}", flush=True)
    if only < 0:
        encode(str(work), out, loops)
        _contact(work).save(out.with_name(f"{out.stem}_frames.jpg"), quality=90)


def _contact(work: Path):
    """Every frame of a finished film on one page, numbered."""
    from PIL import Image, ImageDraw, ImageFont

    pages = [Image.open(p).convert("RGB") for p in sorted(work.glob("[0-9]*.png"))]
    w, h, cols = 480, round(480 * pages[0].height / pages[0].width), 6 if len(pages) > 15 else 5
    sheet = Image.new("RGB", (cols * w, -(-len(pages) // cols) * h), "white")
    d = ImageDraw.Draw(sheet)
    for i, page in enumerate(pages):
        x, y = i % cols * w, i // cols * h
        sheet.paste(page.resize((w, h), Image.LANCZOS), (x, y))
        d.text((x + w - 14, y + 2), f"第 {i} 格", fill="#FFC34D", font=ImageFont.truetype(FONT, 20), anchor="ra")
    return sheet


def _grid(name: str, views: list, cells: list, size: int):
    from PIL import Image, ImageDraw, ImageFont

    cols, head = 1 if len(cells) == 1 else 2, 56
    page = Image.new("RGB", (cols * size, head + -(-len(cells) // cols) * size), "#1D2433")
    d = ImageDraw.Draw(page)
    d.text((14, 6), f"{name}　{CLIP_NAMES[name]}", fill="white", font=ImageFont.truetype(FONT, 24))
    d.text((14, 35), MADE, fill="#C9D0DC", font=ImageFont.truetype(FONT, 15))
    for i, (view, cell) in enumerate(zip(views, cells)):
        x, y = i % cols * size, head + i // cols * size
        page.paste(cell, (x, y))
        d.text((x + 12, y + 10), VIEW_NAMES[view], fill="#1D2433", font=ImageFont.truetype(FONT, 22))
    return page


def encode(work: str, out: Path, loops: int, fps: int = sk.FPS) -> None:
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-stream_loop", str(loops - 1), "-framerate", str(fps), "-i", f"{work}/%04d.png",
                    "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", str(out)], check=True)


def open_rest(blend: str) -> None:
    """Opens a rig file with the armature in the rest pose."""
    bpy.ops.wm.open_mainfile(filepath=str(Path(blend).resolve()))
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    arm.animation_data_clear()
    sk.set_pose(arm, {bone: np.eye(4) for bone in sk.BONES})


def load(blend: str) -> Cloud:
    open_rest(blend)
    return Cloud([o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("R5_")])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--clips", default="RunShoot")
    ap.add_argument("--views", default="sideL,back,front,game")
    ap.add_argument("--count", type=int, default=8)
    ap.add_argument("--size", type=int, default=220)
    ap.add_argument("--loops", type=int, default=3)
    ap.add_argument("--out", required=True, help="folder for <clip>.jpg, or <clip>_<view>.mp4 with --mp4")
    ap.add_argument("--mp4", action="store_true")
    ap.add_argument("--cycles", type=int, default=0, help="samples; path-traces the MP4 instead of drawing points")
    ap.add_argument("--still", type=int, default=-1, help="with --cycles: only this key, as a PNG")
    ap.add_argument("--threads", type=int, default=0, help="with --cycles: CPU threads, 0 for all")
    a = ap.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if a.cycles:
        open_rest(a.blend)
        for name in a.clips.split(","):
            trace(name, a.views.split(","), out / f"{name}_traced.mp4", a.size, a.cycles, a.loops, a.threads, a.still)
        return
    cloud = load(a.blend).thin(0.45 * SPAN / a.size)
    for name in a.clips.split(","):
        if a.mp4:
            for view in a.views.split(","):
                film(cloud, name, view, out / f"{name}_{view}.mp4", a.size, a.loops)
        else:
            from PIL import Image

            Image.fromarray(sheet(cloud, name, a.views.split(","), a.count, a.size)).save(out / f"{name}.jpg", quality=88)
        print(f"drew {name}", flush=True)


if __name__ == "__main__":
    main()
