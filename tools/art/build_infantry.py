"""Builds the three infantry models and checks them (P4-A6.0).

    python tools/art/build_infantry.py [--out prototypes/infantry/models] [--no-export]

Writes infantry_<quality>.glb and infantry_stats.json. --no-export only builds and checks the
geometry, which needs numpy and scipy but not Blender.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))

import infantry_materials as mat  # noqa: E402
import infantry_parts as parts  # noqa: E402

# Triangle budgets of the spec, chapter 6. Research budgets, reported rather than enforced.
BUDGETS = {"lite": (300, 500), "standard": (700, 1000), "high": (1500, 2000)}
# Half the formation spacing: a wider model would reach into its neighbour's slot.
MAX_HALF_WIDTH = 0.21


def check(mesh: dict, name: str) -> list[str]:
    """Problems with a built mesh. Empty when it is sound."""
    problems = []
    pos, nrm, tris = mesh["pos"], mesh["nrm"], mesh["tris"]
    if mesh["dropped_degenerate"]:
        # Expected only where a helmet ring collapses onto its pole.
        print(f"  {name}: {mesh['dropped_degenerate']} collapsed triangles dropped")
    cross = np.cross(pos[tris[:, 1]] - pos[tris[:, 0]], pos[tris[:, 2]] - pos[tris[:, 0]])
    if (np.linalg.norm(cross, axis=1) < 1e-10).any():
        problems.append("degenerate triangles")
    # Winding must agree with the shading normals, or Godot culls the face.
    facing = np.einsum("ij,ij->i", cross, nrm[tris].sum(axis=1))
    if (facing <= 0).any():
        problems.append(f"{int((facing <= 0).sum())} triangles wound against their normals")
    keys = {tuple(sorted(tuple(np.round(pos[i], 5)) for i in t)) for t in tris}
    if len(keys) != len(tris):
        problems.append(f"{len(tris) - len(keys)} duplicate triangles")
    if abs(np.linalg.norm(nrm, axis=1) - 1.0).max() > 1e-3:
        problems.append("normals are not unit length")
    lo, hi = pos.min(axis=0), pos.max(axis=0)
    if abs(lo[1]) > 1e-4:
        problems.append(f"feet are at y = {lo[1]:.4f}, not 0")
    if abs(hi[1] - mat.HEIGHT) > 0.01:
        problems.append(f"height is {hi[1]:.3f}, not {mat.HEIGHT}")
    if max(abs(lo[0]), hi[0]) > MAX_HALF_WIDTH:
        problems.append(f"half width {max(abs(lo[0]), hi[0]):.3f} exceeds {MAX_HALF_WIDTH}")
    if set(np.unique(mesh["part"])) != set(mat.PIVOTS):
        problems.append("not every animation part has vertices")
    return problems


def stats(mesh: dict, name: str) -> dict:
    lo, hi = mesh["pos"].min(axis=0), mesh["pos"].max(axis=0)
    budget = BUDGETS[name]
    return {
        "triangles": int(len(mesh["tris"])),
        "vertices": int(len(mesh["pos"])),
        "budget": list(budget),
        "in_budget": bool(budget[0] <= len(mesh["tris"]) <= budget[1]),
        "bounds_min": [round(float(v), 4) for v in lo],
        "bounds_max": [round(float(v), 4) for v in hi],
        "vertices_per_part": {
            mat.PART_NAMES[p]: int((mesh["part"] == p).sum()) for p in sorted(mat.PIVOTS)
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="prototypes/infantry/models")
    parser.add_argument("--no-export", action="store_true")
    args = parser.parse_args()
    out = Path(args.out)
    report = {
        "generator": "tools/art/build_infantry.py",
        "height": mat.HEIGHT,
        "waist_y": mat.WAIST_Y,
        "muzzle": [round(float(v), 4) for v in parts.muzzle_position()],
        "pivots": {mat.PART_NAMES[p]: list(v) for p, v in mat.PIVOTS.items()},
        "palette_srgb": mat.PALETTE_SRGB,
        "models": {},
    }
    failed = False
    for name, quality in parts.QUALITIES.items():
        mesh = parts.build_soldier(quality)
        problems = check(mesh, name)
        info = stats(mesh, name)
        report["models"][name] = info
        note = "" if info["in_budget"] else f"  (outside budget {info['budget']})"
        print(f"{name}: {info['triangles']} triangles, {info['vertices']} vertices{note}")
        for problem in problems:
            failed = True
            print(f"  error: {problem}", file=sys.stderr)
        if not args.no_export and not problems:
            import export_glb

            out.mkdir(parents=True, exist_ok=True)
            path = out / f"infantry_{name}.glb"
            export_glb.export(mesh, path)
            info["glb_bytes"] = path.stat().st_size
    if not args.no_export and not failed:
        import bpy

        report["bpy_version"] = bpy.app.version_string
        (out / "infantry_stats.json").write_text(json.dumps(report, indent="\t") + "\n")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
