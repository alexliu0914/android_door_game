"""Lays the raw Godot captures out as the labelled comparison pictures of P4-A6.0.

    python tools/art/compose_previews.py <raw_dir> <out_dir>

Every picture is made of unedited engine frames placed side by side with a caption strip; the
single-frame ones are plain copies.
"""

from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

CAPTION_HEIGHT = 96
CAPTION_BG = (18, 24, 38)
STATS = Path(__file__).resolve().parents[2] / "prototypes/infantry/models/infantry_stats.json"


def _font(size: int) -> ImageFont.ImageFont:
    return ImageFont.load_default(size=size)


def side_by_side(raw: Path, out: Path, name: str, columns: list[tuple[str, str]]) -> None:
    frames = [Image.open(raw / f"{shot}.png").convert("RGB") for shot, _ in columns]
    width, height = frames[0].size
    sheet = Image.new("RGB", (width * len(frames), height + CAPTION_HEIGHT), CAPTION_BG)
    draw = ImageDraw.Draw(sheet)
    for i, (frame, (_, label)) in enumerate(zip(frames, columns)):
        sheet.paste(frame, (i * width, CAPTION_HEIGHT))
        draw.text((i * width + 28, 22), label, font=_font(44), fill=(240, 244, 255))
    sheet.save(out / f"{name}.png", optimize=True)


def grid(raw: Path, out: Path, name: str, rows: list[list[tuple[str, str]]], box: tuple) -> None:
    """Close-ups: each raw frame cropped to `box`, one row per view."""
    cell_w, cell_h = box[2] - box[0], box[3] - box[1]
    sheet = Image.new(
        "RGB", (cell_w * len(rows[0]), (cell_h + CAPTION_HEIGHT) * len(rows)), CAPTION_BG
    )
    draw = ImageDraw.Draw(sheet)
    for r, row in enumerate(rows):
        top = r * (cell_h + CAPTION_HEIGHT)
        for c, (shot, label) in enumerate(row):
            frame = Image.open(raw / f"{shot}.png").convert("RGB").crop(box)
            sheet.paste(frame, (c * cell_w, top + CAPTION_HEIGHT))
            draw.text((c * cell_w + 28, top + 22), label, font=_font(44), fill=(240, 244, 255))
    sheet.save(out / f"{name}.png", optimize=True)


def main() -> int:
    raw, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    models = json.loads(STATS.read_text())["models"]
    tris = {name: f"{name.capitalize()}  {info['triangles']} tris" for name, info in models.items()}
    for source, target in (
        ("game_1", "04_infantry_game_camera"),
        ("new_30", "07_army_30"),
        ("new_150", "08_army_150"),
        ("new_300_standard", "09_army_300"),
    ):
        shutil.copyfile(raw / f"{source}.png", out / f"{target}.png")
    width, height = Image.open(raw / "game_1.png").size
    # The soldier stands in the middle of a close-up frame.
    box = (int(width * 0.12), int(height * 0.22), int(width * 0.88), int(height * 0.68))
    grid(
        raw,
        out,
        "05_quality_comparison",
        [
            [(f"close_front_{q}", tris[q]) for q in models],
            [(f"close_back_{q}", f"{q.capitalize()}  back") for q in models],
        ],
        box,
    )
    side_by_side(
        raw,
        out,
        "06_before_after",
        [
            ("old_30", "v0.1.7 block, 30"),
            ("new_30", "New infantry, 30"),
            ("old_300", "v0.1.7 block, 300"),
            ("new_300_standard", "New infantry, 300"),
        ],
    )
    side_by_side(
        raw,
        out,
        "10_shadow_comparison",
        [("new_300_standard", "A: no shadow"), ("new_300_shadow", "B: contact shadow")],
    )
    side_by_side(
        raw, out, "11_army_300_quality", [(f"new_300_{q}", f"300 x {tris[q]}") for q in models]
    )
    side_by_side(
        raw,
        out,
        "12_extra_scale_comparison",
        [
            ("new_300_standard", "Scale 1.00 (0.90 m)"),
            ("new_300_scale_085", "Scale 0.85"),
            ("new_300_scale_070", "Scale 0.70"),
        ],
    )
    # An enlarged detail of the unscaled 300 frame; 09_army_300.png stays the reference.
    frame = Image.open(raw / "new_300_standard.png").convert("RGB")
    crop = frame.crop((0, int(height * 0.52), width, int(height * 0.9)))
    crop.resize((width * 2, crop.height * 2), Image.LANCZOS).save(
        out / "13_extra_army_300_detail_2x.png", optimize=True
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
