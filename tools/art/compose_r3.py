"""Lays out the R3 comparison sheets from the Cycles renders and the two reference pictures.

Usage: python tools/art/compose_r3.py [--out build/art_r3] [--reference docs/art/reference/r3]
                                      [--r2 build/art_preview/raw]

The reference pictures only ever appear beside the renders, each under its own label. Nothing
from them is blended into a render.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from r3 import spec  # noqa: E402

BG = "#E7DFD8"
INK = "#1E2233"
BAR = "#141A2A"
OFFLINE = "Blender Cycles offline render"
# Turnaround measurements on the 1500 px wide copy (see r3/spec.py): label, y, where it is used.
LEVELS = [
    ("helmet top", 38, "0.860 m"), ("brim", 180, "0.701"), ("eye line", 208, "0.670"),
    ("chin", 305, "0.561"), ("cape edge", 378, "0.479"), ("belt", 478, "0.367"),
    ("crotch", 560, "0.275"), ("cuff top", 645, "0.180"), ("boot top", 690, "0.130"),
    ("ground", 806, "0"),
]
WIDTHS = [("helmet 0.336 m", 108, 408, 150), ("ear cups 0.396", 78, 432, 228),
          ("cape 0.330", 105, 400, 372), ("waist 0.208", 165, 351, 500),
          ("stance 0.330", 100, 420, 790)]


def font(size: int) -> ImageFont.ImageFont:
    return ImageFont.load_default(size=size)


def fit(image: Image.Image, width: int | None = None, height: int | None = None) -> Image.Image:
    if width:
        return image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
    return image.resize((round(image.width * height / image.height), height), Image.LANCZOS)


def labelled(image: Image.Image, text: str, size: int = 30) -> Image.Image:
    bar = size + 22
    out = Image.new("RGB", (image.width, image.height + bar), BAR)
    out.paste(image, (0, bar))
    ImageDraw.Draw(out).text((14, 9), text, fill="#FFFFFF", font=font(size))
    return out


def row(images: list[Image.Image], gap: int = 0, background: str = BG) -> Image.Image:
    height = max(i.height for i in images)
    out = Image.new("RGB", (sum(i.width for i in images) + gap * (len(images) - 1), height), background)
    x = 0
    for image in images:
        out.paste(image, (x, 0))
        x += image.width + gap
    return out


def column(images: list[Image.Image], gap: int = 0, background: str = BG) -> Image.Image:
    width = max(i.width for i in images)
    out = Image.new("RGB", (width, sum(i.height for i in images) + gap * (len(images) - 1)), background)
    y = 0
    for image in images:
        out.paste(image, (0, y))
        y += image.height + gap
    return out


class Sheets:
    def __init__(self, out: Path, reference: Path, r2: Path) -> None:
        self.out = out
        self.r2 = r2
        self.turnaround = Image.open(reference / "infantry-turnaround.jpg").convert("RGB")
        self.concept = Image.open(reference / "infantry-concept.jpg").convert("RGB")
        self.k = self.turnaround.width / 1500.0

    def render(self, name: str) -> Image.Image:
        return Image.open(self.out / f"{name}.png").convert("RGB")

    def ref(self, x0: int, y0: int, x1: int, y1: int) -> Image.Image:
        k = self.k
        return self.turnaround.crop((round(x0 * k), round(y0 * k), round(x1 * k), round(y1 * k)))

    def save(self, image: Image.Image, name: str) -> None:
        image.save(self.out / f"{name}.png")
        print(f"wrote {name}.png {image.size}")

    def reference_analysis(self) -> None:
        """01: the measured levels and widths on the turnaround, the ratios and the palette."""
        scale = 1.6
        front = fit(self.ref(0, 20, 520, 830), width=round(520 * scale))
        draw = ImageDraw.Draw(front)
        small = font(20)
        for name, y, metres in LEVELS:
            py = (y - 20) * scale
            draw.line([(0, py), (front.width, py)], fill="#D02020", width=2)
            draw.text((6, py - 24), f"{name}  {metres}", fill="#B01010", font=small)
        for name, x0, x1, y in WIDTHS:
            py = (y - 20) * scale
            draw.line([(x0 * scale, py), (x1 * scale, py)], fill="#0A7A2A", width=4)
            draw.text((x1 * scale - 150, py + 4), name, fill="#075A1E", font=small)
        side = fit(self.ref(560, 20, 940, 830), height=front.height)
        panel = Image.new("RGB", (760, front.height), "#FFFFFF")
        text = ImageDraw.Draw(panel)
        lines = [
            "Reference B, measured (1 px = 0.00112 m, height 0.86 m)",
            "",
            "Head with helmet : 267 px  -> 2.9 heads tall",
            "Helmet width     : 39% of the height",
            "Face opening     : 100 px half width, brim to chin 125 px",
            "Shoulders (cape) : 0.98 x helmet width",
            "Torso            : waist 186 px wide, 183 px deep (round)",
            "Arm              : 125 px shoulder to cuff, mitten 75 px",
            "Leg below crotch : 245 px = 32% of the height",
            "Boot             : 116 px tall, 190 px long, sole 30 px",
            "Pack             : 225 x 145 x 90 px, top under the cape",
            "Cape             : 75 px drop on the shoulder, V at the back",
            "",
            "Used as: tools/art/r3/spec.py",
            "",
            "Palette sampled from Reference B (unshaded estimate):",
        ]
        y = 20
        for line in lines:
            text.text((20, y), line, fill=INK, font=font(24))
            y += 34
        keys = ["helmet", "stripe", "gold", "skin", "hair", "uniform", "cape", "leather",
                "leather_dark", "belt", "cream", "boot", "sole", "gun", "gun_orange"]
        for index, key in enumerate(keys):
            cx = 20 + (index % 3) * 245
            cy = y + 10 + (index // 3) * 74
            text.rounded_rectangle((cx, cy, cx + 60, cy + 60), 10, fill=spec.PALETTE[key],
                                   outline="#888888")
            text.text((cx + 70, cy + 4), key, fill=INK, font=font(20))
            text.text((cx + 70, cy + 30), spec.PALETTE[key], fill="#555555", font=font(20))
        sheet = row([labelled(front, "Reference B front: levels and widths"),
                     labelled(side, "Reference B side"), labelled(panel, "Proportions and palette")])
        self.save(sheet, "01_reference_analysis")

    def three_views(self, prefix: tuple[str, str, str], label: str, name: str) -> None:
        """Reference B over the model for the front, side and back views, at one scale."""
        boxes = [(0, 20, 516, 826), (492, 20, 1008, 826), (990, 20, 1500, 826)]
        height = 1000
        tops, bottoms = [], []
        for box, shot, view in zip(boxes, prefix, ("front", "side", "back")):
            tops.append(labelled(fit(self.ref(*box), height=height), f"Reference B, {view} (concept art)"))
            # The orthographic renders frame 1.0 m; the reference crop frames 806 px = 0.903 m.
            image = self.render(shot)
            span = image.height * (806 * spec.PX) / 1.0
            # The crop runs from 20 px under the ground to 18 px over the helmet: centre 0.429 m.
            centre_y = image.height * (0.5 + (0.43 - 0.4288) / 1.0)
            top = round(centre_y - span / 2)
            half = round(span * (box[2] - box[0]) / 806 / 2)
            crop = image.crop((image.width // 2 - half, top, image.width // 2 + half, round(top + span)))
            bottoms.append(labelled(fit(crop, height=height), f"{label}, {view} ({OFFLINE})"))
        width = max(sum(i.width for i in tops), sum(i.width for i in bottoms))
        self.save(column([fit(row(tops), width=width), fit(row(bottoms), width=width)]), name)

    def r2_vs_r3(self) -> None:
        cells = []
        for view in ("front", "side", "back"):
            path = self.r2 / f"cycles_r2_{view}.png"
            if not path.exists():
                print(f"skipped 15_R2_vs_R3: {path} is missing")
                return
            cells.append(labelled(fit(Image.open(path).convert("RGB"), height=1000),
                                  f"R2 Standard, 1098 triangles, {view}"))
        lower = [labelled(fit(self.render(shot), height=1000), f"R3 master model, {view}")
                 for shot, view in (("05_R3_front", "front"), ("06_R3_side", "side"),
                                    ("07_R3_back", "back"))]
        width = min(sum(i.width for i in cells), sum(i.width for i in lower))
        self.save(column([fit(row(cells), width=width), fit(row(lower), width=width)]), "15_R2_vs_R3")

    def concept_vs_r3(self) -> None:
        self.three_views(("05_R3_front", "06_R3_side", "07_R3_back"), "R3", "16_Concept_vs_R3")
        k = self.concept.width / 1042.0
        art = self.concept.crop((0, 0, round(365 * k), round(350 * k)))
        pair = row([labelled(fit(art, height=1000), "Reference A (concept art)"),
                    labelled(fit(self.render("12_R3_holding_weapon"), height=1000),
                             f"R3 holding the weapon ({OFFLINE})"),
                    labelled(fit(self.render("extra_R3_hold_back"), height=1000),
                             f"R3 from behind ({OFFLINE})")])
        self.save(pair, "extra_ConceptA_vs_R3")
        face = self.ref(120, 150, 400, 340)
        close = self.render("09_R3_face_closeup")
        self.save(row([labelled(fit(face, height=900), "Reference B face (concept art)"),
                       labelled(fit(close, height=900), f"R3 face ({OFFLINE})")]),
                  "extra_face_vs_reference")

    def weapon(self) -> None:
        gun = self.ref(580, 840, 910, 1060)
        self.save(row([labelled(fit(gun, height=800), "Reference B weapon (concept art)"),
                       labelled(fit(self.render("11_R3_weapon"), height=800), f"R3 weapon ({OFFLINE})"),
                       labelled(fit(self.render("extra_R3_weapon_side"), height=800), "R3 weapon, side")]),
                  "extra_weapon_vs_reference")

    def game_views(self) -> None:
        for name, title in (("17_R3_game_camera", "1 soldier"), ("18_R3_army_10", "10 soldiers"),
                            ("19_R3_army_30", "30 soldiers")):
            full = labelled(fit(self.render(name), height=1500),
                            f"Game camera (32 deg, fov 52), {title}")
            zoom = labelled(fit(self.render(f"{name}_zoom"), height=1500), "Same camera, 4x zoom")
            sheet = labelled(row([full, zoom], gap=12, background=BAR),
                             f"{OFFLINE}; formation slots and camera copied from the game", 26)
            sheet.save(self.out / f"{name}_sheet.png")
            print(f"wrote {name}_sheet.png")

    def final(self) -> None:
        hero = fit(self.render("12_R3_holding_weapon"), height=1500)
        small = [fit(self.render(n), height=500) for n in ("05_R3_front", "06_R3_side", "07_R3_back")]
        poses = [fit(self.render(n), height=750) for n in ("13_R3_running_pose", "14_R3_shooting_pose")]
        sheet = row([hero, column(small), column(poses)])
        self.save(labelled(sheet, f"P4-A6.0-R3 infantry master model. {OFFLINE}, not a game frame.", 34),
                  "20_R3_final_presentation")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="build/art_r3")
    parser.add_argument("--reference", default="docs/art/reference/r3")
    parser.add_argument("--r2", default="build/art_preview/raw")
    args = parser.parse_args()
    sheets = Sheets(Path(args.out), Path(args.reference), Path(args.r2))
    sheets.reference_analysis()
    sheets.three_views(("02_R3_gray_front", "03_R3_gray_side", "04_R3_gray_back"), "R3 grey model",
                       "extra_reference_vs_gray")
    sheets.r2_vs_r3()
    sheets.concept_vs_r3()
    sheets.weapon()
    sheets.game_views()
    sheets.final()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
