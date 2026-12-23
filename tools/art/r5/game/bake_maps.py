"""Turns the raw values of bake.run() into the three textures the game loads: base colour (sRGB), normal (OpenGL, +Y up) and
occlusion, roughness, metallic in one picture, as glTF packs them."""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

DARKEST = 0.3  # occlusion of a spot that sees nothing: joints move, so no crease may be painted black


def _shrink(values: np.ndarray, hit: np.ndarray, size: int) -> tuple:
    """The mean over the texels that were hit, and which small texels have any."""
    k = values.shape[0] // size
    total = (values * hit[..., None]).reshape(size, k, size, k, -1).sum((1, 3))
    count = hit.reshape(size, k, size, k).sum((1, 3)).astype(np.float32)
    return total / np.maximum(count, 1.0)[..., None], count > 0.0


def _spread(values: np.ndarray, known: np.ndarray, steps: int) -> tuple:
    """Grows the known texels outwards, one texel per step, each new one the mean of its known neighbours."""
    for _ in range(steps):
        if known.all():
            break
        wide, there = np.pad(values * known[..., None], ((1, 1), (1, 1), (0, 0))), np.pad(known, 1).astype(np.float32)
        total, count = np.zeros_like(values), np.zeros(known.shape, np.float32)
        for dy in (0, 1, 2):
            for dx in (0, 1, 2):
                window = (slice(dy, dy + known.shape[0]), slice(dx, dx + known.shape[1]))
                total += wide[window]
                count += there[window]
        new = ~known & (count > 0.0)
        values[new] = total[new] / count[new][:, None]
        known = known | new
    return values, known


def fill(values: np.ndarray, known: np.ndarray) -> np.ndarray:
    """Pads every island by four texels and then fills the rest from ever coarser versions of the picture, so that no mipmap
    mixes a background colour into the soldier."""
    values, known = _spread(values.copy(), known, 4)
    if known.all() or values.shape[0] <= 4:
        return _spread(values, known, 8)[0]
    small, some = _shrink(values, known, values.shape[0] // 2)
    below = fill(small, some).repeat(2, 0).repeat(2, 1)
    values[~known] = below[~known]
    return values


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)


def finish(raw: dict, size: int) -> dict:
    """Map name -> (size, size, 3) array of 8 bit values, first row at the top."""
    hit = raw["hit"]
    base, known = _shrink(raw["base"], hit, size)
    base = np.clip(fill(base, known), 0.0, 1.0)
    base = np.where(base <= 0.0031308, base * 12.92, 1.055 * base ** (1 / 2.4) - 0.055)
    normal, _ = _shrink(raw["normal"] * 2.0 - 1.0, hit, size)
    normal = _unit(fill(_unit(normal), known)) * 0.5 + 0.5
    surface, _ = _shrink(np.concatenate([raw["shade"][..., :1], raw["surface"][..., :2]], -1), hit, size)
    surface[..., 0] = DARKEST + (1.0 - DARKEST) * surface[..., 0]
    maps = {"base": base, "normal": normal, "orm": fill(surface, known)}
    return {name: np.round(np.clip(m, 0.0, 1.0) * 255.0).astype(np.uint8)[::-1] for name, m in maps.items()}


def save(raw: dict, folder: Path, name: str, size: int) -> dict:
    """Writes <folder>/<name>_base.png, _normal.png and _orm.png. Returns their paths."""
    out = {}
    for kind, picture in finish(raw, size).items():
        out[kind] = Path(folder) / f"{name}_{kind}.png"
        Image.fromarray(picture).save(out[kind], optimize=True)
    return out
