"""Writes the import settings that the R5 models need into Godot's .import files. Needs nothing but Python.

  python tools/art/r5/game/fix_import.py [folder]      then import once more; the .import files belong in the repo

Godot's defaults would thin out the animation keys, add detail levels and shadow meshes the army never draws, and store
the textures uncompressed. Run it again whenever a .import file was made anew; it changes nothing that is already right.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

MODELS = Path(__file__).resolve().parents[4] / "prototypes/infantry/r5/models"
MODEL = {"meshes/ensure_tangents": "true", "meshes/generate_lods": "false", "meshes/create_shadow_meshes": "false",
         "meshes/force_disable_compression": "true"}
SOLDIERS = ("infantry_r5_lite", "infantry_r5_standard")  # the folder also holds the island, whose settings are its own
KEEP_KEYS = '_subresources={\n"nodes": {\n"PATH:AnimationPlayer": {\n"optimizer/enabled": false\n}\n}\n}\n'
TEXTURE = {"compress/mode": "2", "mipmaps/generate": "true", "detect_3d/compress_to": "0"}  # 2: compressed in video memory


def _put(text: str, key: str, value: str) -> str:
    text, count = re.subn(rf"(?m)^{re.escape(key)}=.*$", lambda _: f"{key}={value}", text)
    if count != 1:
        raise SystemExit(f"{key} stands {count} times in the .import file; has Godot renamed it?")
    return text


def fixed(name: str, text: str) -> str:
    if name.endswith(".glb.import"):
        for key, value in MODEL.items():
            text = _put(text, key, value)
        return re.sub(r"(?ms)^_subresources=.*?^(?=\w+/)", lambda _: KEEP_KEYS, text, count=1)
    for key, value in TEXTURE.items():
        text = _put(text, key, value)
    return _put(text, "compress/normal_map", "1" if "_normal." in name else "2")


def fix(folder: Path) -> dict:
    """File name -> changed or fine."""
    out = {}
    for path in sorted(p for name in SOLDIERS for p in Path(folder).glob(f"{name}*.import")):
        old = path.read_text()
        new = fixed(path.name, old)
        out[path.name] = "fine" if new == old else "changed"
        if new != old:
            path.write_text(new)
    return out


if __name__ == "__main__":
    result = fix(Path(sys.argv[1]) if len(sys.argv) > 1 else MODELS)
    print("\n".join(f"{name}: {state}" for name, state in result.items()) or "no .import files yet: let Godot import the models first")
