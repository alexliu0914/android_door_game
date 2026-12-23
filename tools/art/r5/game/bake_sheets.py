"""Sheets that hold the two baked game models against the high-poly soldier.

  python game/bake_sheets.py --build <folder of build_game.py --blend --extra 512> --out <folder> [--sheets models,sizes,maps]

All pictures are path-traced in Blender with the same lamps and camera for every model, so what differs is the model.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import bpy
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from bust import figure  # noqa: E402
from compose5 import CARD, INK, SOFT  # noqa: E402
from game import clips  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game.render_anim import Studio, open_rest  # noqa: E402
from game.show_kit import Sheet  # noqa: E402

MADE = "Blender 離線算圖（同一盞燈、同一個鏡頭；不是遊戲畫面）"
MID = (0.0, 0.0, 0.43)
# caption: (clip, key, azimuth, elevation, middle, metres across)
NEAR = {"左前方，瞄準": ("Aim", 0, 38, 6, (0.0, -0.03, 0.43), 1.02), "臉部": ("Aim", 0, 8, 2, (0.0, -0.04, 0.63), 0.44),
        "右後方，跑步射擊": ("RunShoot", 4, 215, 12, MID, 1.02), "遊戲鏡頭角度，跑步射擊": ("RunShoot", 11, 180, 32, MID, 1.02)}
SMALLS = (("RunShoot", 4, 180, 32), ("RunShoot", 11, 180, 32), ("RunShoot", 4, 150, 28), ("Aim", 0, 38, 20))
HEIGHT = 0.874


class Booth:
    def __init__(self, build: Path, out: Path, samples: int) -> None:
        open_rest(str(build / "infantry_r5_game.blend"))
        self.build, self.parts = build, out / "parts"
        self.parts.mkdir(parents=True, exist_ok=True)
        self.studio, self.samples = Studio((800, 800), samples), samples
        self.high = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("R5_")]
        self.count = figure.count(self.high)[0]
        self.low = {lod: bpy.data.objects[f"infantry_r5_{lod}"] for lod in ("standard", "lite")}
        self.pictures = {(lod, Path(node.image.filepath_raw).stem): node for lod, low in self.low.items()
                         for node in low.material_slots[0].material.node_tree.nodes if node.type == "TEX_IMAGE"}
        for low in self.low.values():  # the army's shader reflects half as much as Blender's default
            nodes = low.material_slots[0].material.node_tree.nodes
            next(n for n in nodes if n.type == "BSDF_PRINCIPLED").inputs["Specular IOR Level"].default_value = 0.25
        self.pose = None

    def textures(self, pixels: int) -> None:
        for (lod, kind), node in self.pictures.items():
            tag = "" if pixels == 1024 else f"_{pixels}"
            image = bpy.data.images.load(str(self.build / f"infantry_r5_{lod}{tag}_{kind}.png"), check_existing=True)
            image.colorspace_settings.name = "sRGB" if kind == "base" else "Non-Color"
            node.image = image

    def shoot(self, who: str, clip: str, key: int, view: tuple, size: int, pixels: int = 1024) -> Image.Image:
        """view: azimuth, elevation, middle, metres across."""
        path = self.parts / f"{who}{pixels}_{clip}{key}_{view[0]}_{view[1]}_{view[3]:.3f}_{size}.png"
        if not path.exists():
            if self.pose != (clip, key):
                self.pose = (clip, key)
                sk.set_pose(self.studio.arm, clips.deltas(clip)[key])
            for obj in self.high:
                obj.hide_render = who != "high"
            for lod, obj in self.low.items():
                obj.hide_render = obj.hide_viewport = who != lod
            self.textures(pixels)
            scene = bpy.context.scene
            scene.render.resolution_x = scene.render.resolution_y = size
            scene.cycles.samples = self.samples if size > 300 else self.samples * 8
            scene.cycles.use_denoising = size > 300
            self.studio.shoot(view, path)
            print("rendered", path.name, flush=True)
        soldier = Image.open(path).convert("RGBA")
        return Image.alpha_composite(Image.new("RGBA", soldier.size, "#C9CCC4" if size < 300 else CARD), soldier).convert("RGB")

    def small(self, who: str, tall: int, spec: tuple, pixels: int = 1024) -> Image.Image:
        """The soldier tall pixels high, then every pixel drawn as 4 x 4."""
        clip, key, az, el = spec
        size = round(tall * 1.35 / 2) * 2
        im = self.shoot(who, clip, key, (az, el, MID, HEIGHT * size / tall), size, pixels)
        return im.resize((size * 4, size * 4), Image.NEAREST)


def grid(booth: Booth, title: str, note: str, rows: list, path: Path, tall: tuple = (90, 60)) -> None:
    """rows: (name, detail, model, texture size). Near pictures above, the same models at army size below."""
    w, left, top = 560, 290, 132
    band, low = 560 + 56, [round(t * 1.35 / 2) * 8 for t in tall]
    s = Sheet(title, note, (left + 4 * (w + 14) + 20, top + len(rows) * band + sum(len(rows) * (h + 14) + 70 for h in low) + 10))
    y = top
    for name, detail, who, pixels in rows:
        s.text(24, y + 230, name, 34)
        for line, words in enumerate(detail.split("、")):
            s.text(24, y + 280 + 34 * line, words, 24, SOFT)
        for k, (caption, (clip, key, *view)) in enumerate(NEAR.items()):
            im = booth.shoot(who, clip, key, tuple(view), 800, pixels)
            s.image.paste(im.resize((w, w), Image.LANCZOS), (left + k * (w + 14), y))
            s.text(left + k * (w + 14) + w / 2, y + w + 8, caption, 26, SOFT, "ma")
        y += band
    for t, h in zip(tall, low):
        s.text(24, y + 14, f"士兵約 {t} 像素高（軍團畫面的大小），放大 4 倍、不做平滑", 32)
        y += 70
        for name, _, who, pixels in rows:
            s.text(24, y + h / 2 - 20, name, 30)
            for k, spec in enumerate(SMALLS):
                s.image.paste(booth.small(who, t, spec, pixels), (left + k * (w + 14) + (w - h) // 2, y))
            y += h + 14
    path.parent.mkdir(parents=True, exist_ok=True)
    s.image.save(path, quality=92)
    print("wrote", path)


def models_sheet(booth: Booth, out: Path) -> None:
    rows = [("高模", f"約 {booth.count / 1e4:.0f} 萬三角形", "high", 1024)]
    rows += [(lod.capitalize(), f"{len(low.data.polygons)} 三角形、1024 貼圖", lod, 1024) for lod, low in booth.low.items()]
    grid(booth, "R5 高模與兩個遊戲用低模（已烘焙貼圖）", MADE, rows, out / "bake_models.jpg")


def sizes_sheet(booth: Booth, out: Path) -> None:
    grid(booth, "Standard 的貼圖尺寸：1024 與 512", MADE,
         [("1024", "全軍團共用一組", "standard", 1024), ("512", "同一次烘焙縮小", "standard", 512)], out / "bake_sizes.jpg")


def maps_sheet(build: Path, out: Path) -> None:
    w, names = 780, {"base": "底色（sRGB）", "normal": "法線（OpenGL，+Y 朝上）", "orm": "R 環境遮蔽、G 粗糙度、B 金屬度"}
    s = Sheet("兩個低模的烘焙貼圖，1024 × 1024", "Blender 離線算圖（Cycles 烘焙，由高模材質逐部位烘出）",
              (230 + 3 * (w + 16) + 10, 190 + 2 * (w + 16)))
    for k, (kind, words) in enumerate(names.items()):
        s.text(230 + k * (w + 16) + w / 2, 132, words, 30, INK, "ma")
        for j, lod in enumerate(("standard", "lite")):
            s.image.paste(Image.open(build / f"infantry_r5_{lod}_{kind}.png").convert("RGB").resize((w, w), Image.LANCZOS),
                          (230 + k * (w + 16), 180 + j * (w + 16)))
            s.text(24, 180 + j * (w + 16) + w / 2, lod.capitalize(), 34)
    s.image.save(out / "bake_maps.jpg", quality=93)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sheets", default="models,sizes,maps")
    ap.add_argument("--samples", type=int, default=24)
    a = ap.parse_args()
    build, out, wanted = Path(a.build).resolve(), Path(a.out).resolve(), a.sheets.split(",")
    out.mkdir(parents=True, exist_ok=True)
    if "maps" in wanted:
        maps_sheet(build, out)
    if "models" in wanted or "sizes" in wanted:
        booth = Booth(build, out, a.samples)
        if "models" in wanted:
            models_sheet(booth, out)
        if "sizes" in wanted:
            sizes_sheet(booth, out)


if __name__ == "__main__":
    main()
