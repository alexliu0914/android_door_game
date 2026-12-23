"""The two soldiers of the game: Standard with about 2000 triangles, Lite with about 1000, gun included.

  python game/lowpoly.py --out <folder> [--source cache.npz]      writes <folder>/lite.blend and standard.blend

  obj = lowpoly.build("lite")      one mesh in the bind pose: vertex groups, one UV layer, one material slot, custom normals

Nothing here is decimated. Round parts are rings laid where a joint or an edge needs them, hard parts are plates and
boxes, and the three gloves are one mitten that is bent with the high-poly hand (lowpoly_hands.py).
Every face carries part_id, its place in PARTS; bake_from() names the high-poly objects that belong to a part, so the bake of
a glove never sees the gun it holds. Faces that no camera can see (under the ear cups, inside cuffs, behind the pack) do not exist.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from game import lowpoly_body, lowpoly_gear, lowpoly_hands, lowpoly_head  # noqa: E402
from game.lowpoly_finish import Joined, to_object  # noqa: E402
from game.lowpoly_fit import PARTS, SOURCES, Source, bake_from  # noqa: E402, F401

LODS = ("lite", "standard")


def pieces(lod: str, source: Source) -> list:
    fine = {"lite": False, "standard": True}[lod]
    head, body, gear = lowpoly_head, lowpoly_body, lowpoly_gear
    out = [p for make in (head.helmet, head.ears, head.face, head.collar, head.cape) for p in make(source, fine)]
    trunk = body.uniform(source, fine)
    weapon = gear.gun(source, fine)
    gear.raise_pockets(source, trunk[0])
    gear.clear_thigh(trunk[0], weapon, 0.0015)
    out += trunk
    out += [p for make in (body.sleeves, body.trouser_cuffs, body.boots, body.glove_cuffs, gear.pack) for p in make(source, fine)]
    out += [lowpoly_hands.glove(source, part, side, fine) for part, side in (("palm", 1), ("fist", 1), ("glove_R", -1))]
    return out + weapon


def high_poly() -> Source:
    """Builds the high-poly soldier in the bind pose in the open scene."""
    import tempfile

    import r5_main
    from game import weights

    with tempfile.TemporaryDirectory() as work:  # only for the eyes' texture files
        objects = weights.bind_soldier(r5_main.materials(True, Path(work)))
    source = Source(objects)
    for obj in objects:
        bpy.data.objects.remove(obj)
    return source


def build(lod: str, source: Source | None = None):
    """The joined mesh object infantry_r5_<lod>. source saves rebuilding the high-poly soldier for the second one."""
    return to_object(Joined(pieces(lod, source or high_poly())), f"infantry_r5_{lod}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--source", default="", help="arrays of the high-poly soldier, instead of building it")
    a = ap.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    from bust import figure

    figure.clear_scene()
    source = Source.load(a.source) if a.source else high_poly()
    bpy.context.preferences.filepaths.save_version = 0
    for lod in LODS:
        figure.clear_scene()
        obj = build(lod, source)
        print(f"{lod}: {len(obj.data.polygons)} triangles, {len(obj.data.vertices)} vertices")
        bpy.ops.wm.save_as_mainfile(filepath=str(out / f"{lod}.blend"))


if __name__ == "__main__":
    main()
