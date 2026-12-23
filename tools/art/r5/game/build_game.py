"""Rebuilds everything the game loads of the R5 soldier: rig and clips, both low-poly models, textures, GLB files, statistics.

  python tools/art/r5/game/build_game.py --out <folder> [--size 1024] [--extra 512] [--blend] [--install] [--godot <binary>]

<folder> gets infantry_r5_lite.glb, infantry_r5_standard.glb, infantry_r5_stats.json and the textures as PNG. --extra also writes
the textures at other sizes. --blend saves infantry_r5_game.blend: the high-poly soldier and both models on one armature.
--install copies the three game files to prototypes/infantry/r5/models; --godot then imports them with the settings they need.
Needs Blender's Python module only (tools/art/requirements.txt); everything is made from the scripts in tools/art/r5.
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import r5_main  # noqa: E402
from bust import figure  # noqa: E402
from game import bake, bake_maps, export, fix_import, lowpoly, rig_build, weights  # noqa: E402
from game import skeleton as sk  # noqa: E402

REPO = Path(__file__).resolve().parents[4]
MODELS = REPO / "prototypes/infantry/r5/models"


class Clock:
    def __init__(self) -> None:
        self.start = self.last = time.time()

    def step(self, words: str) -> None:
        now = time.time()
        print(f"== {words}: {now - self.last:.0f} s", flush=True)
        self.last = now


def build(out: Path, size: int, extra: list, blend: bool) -> list:
    """Returns the files the game needs."""
    clock = Clock()
    figure.clear_scene()
    bpy.context.scene.render.fps = sk.FPS
    soldier = weights.bind_soldier(r5_main.materials(False, out))
    source = lowpoly.Source(soldier)
    clock.step("high-poly soldier")
    lows, textures = {lod: lowpoly.build(lod, source) for lod in lowpoly.LODS}, {}
    clock.step("low-poly meshes")
    for lod, low in lows.items():
        raw = bake.run(low, soldier)
        for pixels in extra:
            bake_maps.save(raw, out, f"infantry_r5_{lod}_{pixels}", pixels)
        textures[lod] = bake_maps.save(raw, out, f"infantry_r5_{lod}", size)
        clock.step(f"textures of {lod}")
    arm = sk.build_armature()
    print("controllers against the computed clips, mm:", rig_build.clip_actions(arm))
    sk.set_pose(arm, {bone: np.eye(4) for bone in sk.BONES})
    clock.step("armature and clips")
    files = {}
    for lod, low in lows.items():
        export.dress(low, arm, textures[lod])
        files[lod] = out / f"infantry_r5_{lod}.glb"
        export.write(low, arm, files[lod])
    stats, table = export.statistics(files, lows, size), out / "infantry_r5_stats.json"
    table.write_text(json.dumps(stats, indent=1) + "\n")
    clock.step("GLB files")
    if blend:
        for obj in soldier:
            weights.bind(obj, arm)
        bpy.ops.file.pack_all()
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(out / "infantry_r5_game.blend"))
        clock.step("blend file")
    faults = []
    for lod, row in stats["lods"].items():
        print(f"{lod}: {row['triangles']} triangles, {row['vertices']} vertices in the GLB, {row['bytes'] / 1e6:.2f} MB,",
              f"height {row['height']} m")
        faults += [f"{lod}: {fault}" for fault in row["faults"]]
    if faults:
        raise SystemExit("broken rules:\n" + "\n".join(faults))
    print(f"done in {time.time() - clock.start:.0f} s")
    return [*files.values(), table]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--extra", default="", help="more texture sizes, only as PNG, such as 512,2048")
    ap.add_argument("--blend", action="store_true")
    ap.add_argument("--install", action="store_true")
    ap.add_argument("--godot", default="")
    a = ap.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    files = build(out, a.size, [int(v) for v in a.extra.split(",") if v], a.blend)
    if a.install:
        MODELS.mkdir(parents=True, exist_ok=True)
        for path in files:
            shutil.copyfile(path, MODELS / path.name)
        print("installed in", MODELS.relative_to(REPO))
    if a.godot:
        for _ in range(2):  # the first run writes the .import files that the second one follows
            subprocess.run([a.godot, "--headless", "--path", str(REPO), "--import"], check=True)
            print("import settings:", fix_import.fix(MODELS))


if __name__ == "__main__":
    main()
