"""Paints the face texture: eyes, brows, mouth and blush on the skin colour.

The picture is drawn from the numbers below (metres from the head centre, as seen from the
front), so it can be edited and regenerated. Run: python -m r3.face_tex <out.png> [size]
"""

from __future__ import annotations

import math
import sys

from PIL import Image, ImageDraw, ImageFilter

from . import spec

FACE_UV = spec.FACE_UV

SKIN = spec.PALETTE["skin"]
EYE_X, EYE_Z = 0.050, 0.012
EYE_WHITE = (0.0285, 0.034)
IRIS = (0.0215, 0.0295)
IRIS_IN = 0.004  # the irises sit slightly towards the nose
BROW = ((0.094, 0.057), (0.026, 0.040), 0.0135)  # outer end, inner end, thickness
MOUTH_Z, MOUTH_HALF, MOUTH_DEPTH = -0.050, 0.037, 0.032
BLUSH = (0.079, -0.027, 0.030)


def _ellipse(draw, to_px, cx, cz, rx, rz, fill) -> None:
    x0, y0 = to_px(cx - rx, cz + rz)
    x1, y1 = to_px(cx + rx, cz - rz)
    draw.ellipse((x0, y0, x1, y1), fill=fill)


def _eye(draw, to_px, side: int) -> None:
    cx = EYE_X * side
    _ellipse(draw, to_px, cx, EYE_Z + 0.0030, EYE_WHITE[0] + 0.0008, EYE_WHITE[1], "#3A2418")
    _ellipse(draw, to_px, cx, EYE_Z - 0.0012, EYE_WHITE[0], EYE_WHITE[1] - 0.0008, "#FFFFFF")
    ix = cx - IRIS_IN * side
    _ellipse(draw, to_px, ix, EYE_Z - 0.002, IRIS[0], IRIS[1], "#3B1E0E")
    _ellipse(draw, to_px, ix, EYE_Z - 0.0045, IRIS[0] - 0.003, IRIS[1] - 0.0045, "#7A4520")
    _ellipse(draw, to_px, ix, EYE_Z - 0.010, IRIS[0] - 0.007, IRIS[1] - 0.014, "#A8662E")
    _ellipse(draw, to_px, ix, EYE_Z - 0.001, 0.0105, 0.0150, "#1E0F08")
    # The same highlight side on both eyes, as painted toy eyes have.
    _ellipse(draw, to_px, ix - 0.0065, EYE_Z + 0.0115, 0.0062, 0.0070, "#FFFFFF")
    _ellipse(draw, to_px, ix + 0.0075, EYE_Z - 0.0140, 0.0030, 0.0034, "#F4E6D8")


def _brow(draw, to_px, side: int) -> None:
    (ox, oz), (ix, iz), thick = BROW
    steps = 24
    upper, lower = [], []
    for i in range(steps + 1):
        t = i / steps
        x = (ox + (ix - ox) * t) * side
        # A gentle arch that drops towards the nose: the determined look of the reference.
        z = oz + (iz - oz) * t + 0.006 * math.sin(t * math.pi)
        width = thick * (0.55 + 0.45 * math.sin(min(t * 1.25 + 0.12, 1.0) * math.pi * 0.5))
        upper.append(to_px(x, z + width * 0.5))
        lower.append(to_px(x, z - width * 0.5))
    draw.polygon(upper + lower[::-1], fill="#3A2317")
    for (x, z), width in (((ox, oz), thick * 0.55), ((ix, iz), thick)):
        _ellipse(draw, to_px, x * side, z, width * 0.5, width * 0.5, "#3A2317")


def _mouth(draw, to_px) -> None:
    steps = 40
    top, bottom, teeth = [], [], []
    for i in range(steps + 1):
        u = i / steps * 2.0 - 1.0
        x = u * MOUTH_HALF
        lift = 0.0075 * abs(u) ** 2.2
        top.append(to_px(x, MOUTH_Z + lift))
        bottom.append(to_px(x, MOUTH_Z + lift - MOUTH_DEPTH * (1.0 - abs(u) ** 2.6) ** 0.62))
        teeth.append(to_px(x, MOUTH_Z + lift - 0.0085 * (1.0 - abs(u) ** 4)))
    draw.polygon(top + bottom[::-1], fill="#8C2B22")
    # Tongue: the lower part of the mouth, clipped by the mouth outline.
    mask = Image.new("L", draw.im.size, 0)
    ImageDraw.Draw(mask).polygon(top + bottom[::-1], fill=255)
    tongue = Image.new("L", draw.im.size, 0)
    tx0, ty0 = to_px(-MOUTH_HALF * 0.72, MOUTH_Z - MOUTH_DEPTH * 0.42)
    tx1, ty1 = to_px(MOUTH_HALF * 0.72, MOUTH_Z - MOUTH_DEPTH * 1.5)
    ImageDraw.Draw(tongue).ellipse((tx0, ty0, tx1, ty1), fill=255)
    from PIL import ImageChops

    draw.bitmap((0, 0), ImageChops.multiply(mask, tongue), fill="#F27C70")
    draw.polygon(top + teeth[::-1], fill="#FFFDF8")
    draw.line(top + bottom[::-1] + [top[0]], fill="#6E1F18", width=max(draw.im.size[0] // 340, 2))


def paint(size: int = 2048) -> Image.Image:
    scale = 2
    full = size * scale
    image = Image.new("RGB", (full, full), SKIN)

    def to_px(x: float, z: float) -> tuple[float, float]:
        return ((0.5 + x / FACE_UV[0]) * full, (0.5 - z / FACE_UV[1]) * full)

    blush = Image.new("L", (full, full), 0)
    blush_draw = ImageDraw.Draw(blush)
    for side in (1, -1):
        _ellipse(blush_draw, to_px, BLUSH[0] * side, BLUSH[1], BLUSH[2], BLUSH[2] * 0.72, 95)
    blush = blush.filter(ImageFilter.GaussianBlur(full * 0.028))
    image.paste(Image.new("RGB", (full, full), "#F7998A"), mask=blush)
    draw = ImageDraw.Draw(image)
    for side in (1, -1):
        _eye(draw, to_px, side)
        _brow(draw, to_px, side)
    _mouth(draw, to_px)
    return image.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    paint(int(sys.argv[2]) if len(sys.argv) > 2 else 2048).save(sys.argv[1])
