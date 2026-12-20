"""Lays the raw captures out as the labelled comparison pictures of P4-A6.0-R2.

    python tools/art/compose_previews.py <raw_dir> <out_dir> [--concept infantry-turnaround.png]

Every picture is made of unedited frames (Godot's, or Blender's for the turnarounds) placed side
by side under a caption; nothing is retouched. Columns of one picture share camera, resolution
and light unless the caption names the difference. Without --concept picture 04 is skipped: the
concept art lives in the art reference branch, not here.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))

import capture_plans as plans  # noqa: E402

CAPTION_HEIGHT = 96
CAPTION_BG = (18, 24, 38)
CAPTION_FG = (240, 244, 255)
STATS = Path(__file__).resolve().parents[2] / "prototypes/infantry/models/infantry_stats.json"
# The ordinary infantry's front, side and back in the concept turnaround (1536 x 1024).
CONCEPT_BOXES = ((90, 20, 570, 500), (520, 20, 1000, 500), (990, 20, 1470, 500))
# A close-up frame: the soldier stands in the middle.
CLOSE_BOX = (0.12, 0.22, 0.88, 0.68)
# A game-camera frame: where the army is.
ARMY_BOX = (0.0, 0.5, 1.0, 0.95)


def _font(size: int) -> ImageFont.ImageFont:
    return ImageFont.load_default(size=size)


def _open(path: Path, box: tuple | None = None, width: int | None = None) -> Image.Image:
    frame = Image.open(path).convert("RGB")
    if box is not None:
        w, h = frame.size
        frame = frame.crop((int(box[0] * w), int(box[1] * h), int(box[2] * w), int(box[3] * h)))
    if width is not None and width != frame.width:
        frame = frame.resize((width, round(frame.height * width / frame.width)), Image.LANCZOS)
    return frame


def sheet(out: Path, name: str, rows: list[list[tuple[Image.Image, str]]]) -> None:
    """Rows of captioned cells. Cells of one row share a size."""
    heights = [row[0][0].height + CAPTION_HEIGHT for row in rows]
    width = max(sum(cell.width for cell, _ in row) for row in rows)
    page = Image.new("RGB", (width, sum(heights)), CAPTION_BG)
    draw = ImageDraw.Draw(page)
    top = 0
    for row, height in zip(rows, heights):
        left = 0
        for cell, label in row:
            page.paste(cell, (left, top + CAPTION_HEIGHT))
            draw.text((left + 24, top + 24), label, font=_font(40), fill=CAPTION_FG)
            left += cell.width
        top += height
    page.save(out / f"{name}.png", optimize=True)


class Composer:
    def __init__(self, raw: Path, out: Path) -> None:
        self.raw = raw
        self.out = out
        stats = json.loads(STATS.read_text())
        self.r1 = stats["models"]
        self.r2 = stats["r2"]["models"]

    def close(self, shot: str, width: int = 820) -> Image.Image:
        return _open(self.raw / f"{shot}.png", CLOSE_BOX, width)

    def army(self, shot: str, width: int = 1080) -> Image.Image:
        return _open(self.raw / f"{shot}.png", ARMY_BOX, width)

    def full(self, shot: str, width: int = 1080) -> Image.Image:
        return _open(self.raw / f"{shot}.png", None, width)

    def turnarounds(self) -> None:
        names = (("front", "01_R1_R2_front"), ("side", "02_R1_R2_side"), ("back", "03_R1_R2_back"))
        for view, name in names:
            row = [
                (_open(self.raw / f"cycles_r1_{view}.png"), f"R1 Standard, {self.r1['standard']['triangles']} tris (Blender)"),
                (_open(self.raw / f"cycles_r2_{view}.png"), f"R2 Standard, {self.r2['standard']['triangles']} tris (Blender)"),
            ]
            sheet(self.out, name, [row])

    def concept(self, path: Path) -> None:
        art = Image.open(path).convert("RGB")
        views = ("front", "side", "back")
        top = [
            (art.crop(box).resize((640, 640), Image.LANCZOS), f"Concept art, {view}")
            for box, view in zip(CONCEPT_BOXES, views)
        ]
        bottom = [
            (_open(self.raw / f"cycles_r2_{view}.png", None, 640), f"R2 Standard, {view} (Blender)")
            for view in views
        ]
        sheet(self.out, "04_concept_vs_R2", [top, bottom])

    def weapon_poses(self) -> None:
        views = (("34", "three-quarter"), ("front", "front"), ("side", "side"))
        rows = []
        for pose, label in (("carry", "Carry (standing, running)"), ("aim", "Aim (shooting)")):
            rows.append([(self.close(f"pose_{pose}_{view}"), f"{label}, {text}") for view, text in views])
        sheet(self.out, "05_weapon_pose_comparison", rows)

    def qualities(self) -> None:
        rows = []
        for side in ("front", "back"):
            rows.append(
                [
                    (self.close(f"close_{side}_{q}"), f"R2 {q.capitalize()}, {self.r2[q]['triangles']} tris, {side}")
                    for q in ("lite", "standard")
                ]
            )
        sheet(self.out, "06_Lite_vs_Standard", rows)

    def lighting(self) -> None:
        labels = {
            "a": "A: game light",
            "b": "B: wrapped sun + sky fill",
            "c": "C: B + vertex AO + highlight + contact shadow",
        }
        rows = [
            [(self.close(f"light_{k}_front", 720), text) for k, text in labels.items()],
            [(self.close(f"light_{k}_back", 720), f"{k.upper()}, back") for k in labels],
            [(self.army(f"light_{k}_30", 720), f"{k.upper()}, 30 soldiers, game camera") for k in labels],
        ]
        sheet(self.out, "07_lighting_comparison", rows)

    def shadows(self) -> None:
        row = [
            (self.full("shadow_off_100"), "Lighting B, no contact shadow"),
            (self.full("shadow_on_100"), "Lighting B + contact shadow (+1 draw call)"),
        ]
        sheet(self.out, "08_shadow_comparison", [row])

    def scales(self) -> None:
        for count, name in ((30, "09_scale_comparison_30"), (100, "10_scale_comparison_100"), (300, "11_scale_comparison_300")):
            row = [
                (self.full(f"scale_{plans.scale_tag(s)}_{count}"), f"R2 x{s:.2f}, {count} soldiers")
                for s in plans.SCALES
            ]
            sheet(self.out, name, [row])

    def stripes(self) -> None:
        tag = plans.scale_tag(plans.CANDIDATE_SCALE)
        rows = [
            [
                (self.close("stripe_wide_back"), "Stripe 0.080 m wide (original)"),
                (self.close("stripe_narrow_back"), "Stripe 0.068 m wide (15% narrower)"),
            ],
            [
                (self.army("stripe_wide_300", 820), f"Original, 300 soldiers, scale 0.{tag[1:]}"),
                (self.army("stripe_narrow_300", 820), f"15% narrower, 300 soldiers, scale 0.{tag[1:]}"),
            ],
        ]
        sheet(self.out, "13_stripe_width_comparison", rows)

    def game_camera(self) -> None:
        rows = []
        for model, label in (("r1", "R1"), ("r2", "R2")):
            rows.append(
                [
                    (self.full(f"{model}_game_{count}", 720), f"{label} Standard x1.00, {count}, Lighting A")
                    for count in (1, 30, 300)
                ]
            )
        sheet(self.out, "14_R1_R2_game_camera", rows)

    def recommended(self) -> None:
        tag = plans.scale_tag(plans.CANDIDATE_SCALE)
        source = self.raw / f"scale_{tag}_300.png"
        shutil.copyfile(source, self.out / "15_R2_recommended_final.png")
        frame = Image.open(source).convert("RGB")
        w, h = frame.size
        crop = frame.crop((0, int(h * 0.56), w, int(h * 0.9)))
        crop.resize((w * 2, crop.height * 2), Image.LANCZOS).save(
            self.out / "12_army_300_detail.png", optimize=True
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw")
    parser.add_argument("out")
    parser.add_argument("--concept")
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    composer = Composer(Path(args.raw), out)
    if (composer.raw / "cycles_r2_front.png").exists():
        composer.turnarounds()
        if args.concept and Path(args.concept).exists():
            composer.concept(Path(args.concept))
        else:
            print("compose_previews: no concept art given, 04_concept_vs_R2 skipped")
    else:
        print("compose_previews: no Blender renders, 01-04 skipped")
    composer.weapon_poses()
    composer.qualities()
    composer.lighting()
    composer.shadows()
    composer.scales()
    composer.stripes()
    composer.game_camera()
    composer.recommended()
    return 0


if __name__ == "__main__":
    sys.exit(main())
