"""Paints the eyeball texture: warm sclera, a dark brown iris that lightens downwards, a soft
pupil and two highlights. The highlights sit on the same side in both eyes."""

from __future__ import annotations

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from .face import EYE_BOX, Style

SIZE = 1024


def _hex(v: str) -> np.ndarray:
    v = v.lstrip("#")
    return np.array([int(v[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)


def _s(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def paint(st: Style, side: int, path: str) -> None:
    n = SIZE
    k = np.linspace(-EYE_BOX, EYE_BOX, n, dtype=np.float32)
    u, v = np.meshgrid(k, -k)  # eye half sizes from the eye centre, v up
    iu, iv = st.iris_shift[0] * side, st.iris_shift[1]
    ru = st.iris
    rv = st.iris * st.eye_w / st.eye_h * st.extra.get("iris_tall", 1.0)  # round in metres
    du, dv = (u - iu) / ru, (v - iv) / rv
    r = np.sqrt(du * du + dv * dv)
    img = np.empty((n, n, 3), dtype=np.float32)
    # Sclera: warm white, a touch cooler and darker towards the outline.
    edge = np.sqrt((u / 1.0) ** 2 + (v / 1.0) ** 2)
    img[:] = _hex("#FFFBF6")
    img += (_hex("#E9E2E0") - img) * _s(0.85, 1.3, edge)[..., None] * 0.22
    # The lower lid's warm light on the white. The R5 eyeball lies flush with the face, so the
    # socket no longer casts it; without it the eye reads larger and colder than the approved one.
    warm = st.extra.get("lid_warmth", 0.0) * _s(0.72, 1.04, edge) * _s(0.10, -0.45, v)
    img += (_hex("#F4CDB6") - img) * warm[..., None]
    # Iris: dark at the top, warm lower down, with a darker rim and fine radial fibres.
    top, low = _hex(st.extra.get("iris_top", "#2E170B")), _hex(st.extra.get("iris_low", "#9A5A26"))
    grad = _s(0.55, -0.85, dv)[..., None]
    iris = top + (low - top) * grad
    ang = np.arctan2(dv, du)
    fibre = 0.5 + 0.5 * np.sin(ang * 46.0 + np.sin(ang * 9.0) * 1.7)
    iris *= (1.0 - 0.10 * fibre * _s(0.35, 0.8, r))[..., None]
    iris += (_hex("#C98A46") - iris) * (np.exp(-((dv + 0.52) / 0.22) ** 2 - (du / 0.55) ** 2) * 0.55)[..., None]
    iris *= (1.0 - 0.55 * _s(0.80, 1.0, r))[..., None]
    pupil = 1.0 - _s(0.40, 0.50, np.sqrt(du * du + (dv - 0.04) ** 2))
    iris += (_hex("#0E0705") - iris) * pupil[..., None]
    inside = 1.0 - _s(0.985, 1.015, r)
    img += (iris - img) * inside[..., None]
    # The lid's soft shadow over the top of the eye.
    shade = _s(0.42, 1.05, v) * 0.20
    img *= (1.0 - shade[..., None] * (1.0 - _hex("#8E7F8A") / 255.0))
    out = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    # Highlights, drawn oversampled so their edges stay clean.
    hl = st.extra.get("highlight", 1.0)
    big = Image.new("L", (n * 2, n * 2), 0)
    draw = ImageDraw.Draw(big)

    def ellipse(cu, cv, a, b, value) -> None:
        x = (0.5 + cu / (2 * EYE_BOX)) * n * 2
        y = (0.5 - cv / (2 * EYE_BOX)) * n * 2
        a, b = a / (2 * EYE_BOX) * n * 2, b / (2 * EYE_BOX) * n * 2
        draw.ellipse((x - a, y - b, x + a, y + b), fill=value)

    ellipse(iu - ru * 0.36, iv + rv * 0.44, ru * 0.23 * hl, rv * 0.22 * hl, 255)
    ellipse(iu + ru * 0.40, iv - rv * 0.40, ru * 0.095 * hl, rv * 0.09 * hl, 215)
    big = big.filter(ImageFilter.GaussianBlur(n * 0.004)).resize((n, n), Image.LANCZOS)
    out.paste(Image.new("RGB", (n, n), "#FFFFFF"), (0, 0), big)
    out.save(path)
