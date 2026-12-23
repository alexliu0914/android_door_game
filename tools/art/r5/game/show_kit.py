"""What the rig sheets are made with: a render booth that keeps the scene loaded, and a page to draw on."""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from compose5 import CARD, INK, PAPER, SOFT, font  # noqa: E402
from game import clips  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game import weights  # noqa: E402
from game.render_anim import Studio, open_rest  # noqa: E402


class Booth:
    """Renders into the parts folder and remembers where a point of the world lies in each picture."""

    def __init__(self, blend: str, out: Path, samples: int, threads: int) -> None:
        open_rest(blend)
        self.parts = out / "parts"
        self.parts.mkdir(parents=True, exist_ok=True)
        self.studio = Studio((700, 700), samples, threads)
        self.arm = self.studio.arm
        self.bound = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("R5_")]
        self.posed: dict = {}

    def pose(self, posed: dict) -> None:
        self.posed = posed
        sk.set_pose(self.arm, posed)

    def shoot(self, name: str, view: tuple, size: int = 700, paper: str = CARD) -> Image.Image:
        path = self.parts / f"{name}.png"
        if not path.exists():
            render = bpy.context.scene.render
            render.resolution_x = render.resolution_y = size
            self.studio.shoot(view, path)
            print("rendered", name, flush=True)
        return self.picture(name, paper)

    def picture(self, name: str, paper: str = CARD) -> Image.Image:
        soldier = Image.open(self.parts / f"{name}.png").convert("RGBA")
        return Image.alpha_composite(Image.new("RGBA", soldier.size, paper), soldier).convert("RGB")

    def show(self, objects: list) -> None:
        for obj in self.bound:
            obj.hide_render = obj not in objects


def spot(p, view: tuple, size: int) -> tuple:
    """Where a world point lies in a square picture of that view."""
    az, el, target, span = view
    a, e = math.radians(az), math.radians(el)
    toward = np.array([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)])
    right = np.array([math.cos(a), math.sin(a), 0.0])
    q = np.asarray(p, float) - np.asarray(target)
    return size * (0.5 + q @ right / span), size * (0.5 - q @ np.cross(toward, right) / span)


def key(clip: str, frame: int) -> dict:
    return clips.deltas(clip)[frame]


# --- drawing -------------------------------------------------------------------------------------
class Sheet:
    def __init__(self, title: str, note: str, size: tuple) -> None:
        self.image = Image.new("RGB", size, PAPER)
        self.draw = ImageDraw.Draw(self.image)
        self.text(28, 18, title, 50)
        self.text(28, 84, note, 28, SOFT)

    def text(self, x: float, y: float, words: str, size: int = 28, fill: str = INK, anchor: str = "la") -> None:
        self.draw.text((x, y), words, fill=fill, font=font(size), anchor=anchor)

    @staticmethod
    def font(size: int):
        return font(size)

    def card(self, x: int, y: int, w: int, h: int, title: str = "") -> None:
        self.draw.rounded_rectangle((x, y, x + w, y + h), 14, fill=CARD)
        if title:
            self.text(x + 20, y + 14, title, 34)

    def picture(self, im: Image.Image, x: int, y: int, w: int, h: int, caption: str, note: str = "") -> None:
        self.draw.rounded_rectangle((x, y, x + w, y + h + (92 if note else 58)), 14, fill=CARD)
        full = w - 12
        im = im.resize((full, full), Image.LANCZOS)
        cut = max(full - h + 6, 0) // 2
        self.image.paste(im.crop((0, cut, full, full - cut)), (x + 6, y + 6))
        self.text(x + 16, y + h + 8, caption, 30)
        if note:
            self.text(x + 16, y + h + 50, note, 24, SOFT)

    def labels(self, rows: list, x: float, side: int, top: float, low: float, size: int = 27) -> None:
        """rows: (anchor, words, colour). Names stand in one column in the order of their anchors, so no line crosses."""
        rows = sorted(rows, key=lambda r: r[0][1])
        step = size * 1.55
        ys: list = []
        for (_, ay), _, _ in rows:
            ys.append(max(ay, ys[-1] + step if ys else top))
        over = ys[-1] - low
        for i in range(len(ys) - 1, -1, -1):
            if over > 0:
                ys[i] = min(ys[i], low - (len(ys) - 1 - i) * step)
        for ((ax, ay), words, colour), y in zip(rows, ys):
            bend = x + side * 34
            self.draw.line([(x + side * 6, y), (bend, y), (ax, ay)], fill=colour, width=3, joint="curve")
            self.draw.ellipse((ax - 6, ay - 6, ax + 6, ay + 6), fill=colour, outline="white", width=2)
            self.text(x, y, words, size, colour, "rm" if side > 0 else "lm")

    def bone(self, a: tuple, b: tuple, colour: str) -> None:
        """The usual double pyramid, thick near its joint."""
        a, b = np.array(a), np.array(b)
        along = b - a
        length = max(float(np.linalg.norm(along)), 1.0)
        across = np.array([-along[1], along[0]]) / length * max(min(length * 0.16, 14.0), 9.0)
        waist = a + along * 0.18
        points = [tuple(p) for p in (a, waist + across, b, waist - across)]
        self.draw.polygon(points, fill=colour)
        self.draw.line([*points, points[0]], fill="white", width=2, joint="curve")
        self.draw.ellipse((*(a - 6), *(a + 6)), fill="white", outline=colour, width=3)


def ends(bone: str, posed: dict) -> tuple:
    """A bone's joint and tip in the world."""
    m, length = sk.rest_bones()[bone]
    return sk.at(posed[bone] @ m, (0, 0, 0)), sk.at(posed[bone] @ m, (0, length, 0))


def pale(im: Image.Image, share: float) -> Image.Image:
    """Faded towards the card, and all the way at the rim, so that no edge of the picture shows."""
    n = im.width
    rim = np.clip(np.minimum(np.arange(n) + 0.5, n - np.arange(n) - 0.5) / (0.12 * n), 0.0, 1.0)
    keep = (1.0 - share) * np.minimum.outer(rim, rim)[..., None]
    return Image.fromarray((np.asarray(im, float) * keep + 255.0 * (1.0 - keep)).astype(np.uint8))


# --- colours on the model ----------------------------------------------------------------------------
def linear(hexed: str) -> np.ndarray:
    v = np.array([int(hexed[i : i + 2], 16) for i in (1, 3, 5)]) / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def shares(obj) -> np.ndarray:
    """Weights of an object's own cage, one column per bone."""
    m, co = np.array(obj.matrix_world), np.empty(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    bones, weight = weights.at(weights.part_of(obj.name), co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3])
    out = np.zeros((len(bones), len(sk.BONES)))
    for k in range(2):
        np.add.at(out, (np.arange(len(bones)), bones[:, k]), weight[:, k])
    return out


def paint(obj, colour: np.ndarray) -> None:
    layer = obj.data.color_attributes.get("shown") or obj.data.color_attributes.new("shown", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", np.c_[colour, np.ones(len(colour))].ravel())


def painted_material():
    made = bpy.data.materials.get("shown") or bpy.data.materials.new("shown")
    made.use_nodes = True
    nodes, links = made.node_tree.nodes, made.node_tree.links
    shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = 0.65
    if not shader.inputs["Base Color"].links:
        node = nodes.new("ShaderNodeVertexColor")
        node.layer_name = "shown"
        links.new(node.outputs["Color"], shader.inputs["Base Color"])
    return made
