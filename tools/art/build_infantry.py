"""Builds the infantry models and checks them: the three R1 models of P4-A6.0 and the R2 models
of its second art round.

    python tools/art/build_infantry.py [--out prototypes/infantry/models] [--no-export]

Writes infantry_<quality>.glb (R1), infantry_r2_<variant>.glb and infantry_stats.json. --no-export only builds and checks the
geometry, which needs numpy and scipy but not Blender.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))

import infantry_ao as ao  # noqa: E402
import infantry_materials as mat  # noqa: E402
import infantry_parts as parts  # noqa: E402
import infantry_r2 as r2  # noqa: E402

# Triangle budgets: R1 from the spec's chapter 6, R2 from the second round's. Research budgets,
# reported rather than enforced.
BUDGETS = {"lite": (300, 500), "standard": (700, 1000), "high": (1500, 2000)}
R2_BUDGETS = {"lite": (400, 550), "standard": (800, 1100)}
# Half the formation spacing: a wider R1 model would reach into its neighbour's slot.
MAX_HALF_WIDTH = 0.21
# R2's arms are thicker: at full size they overlap a neighbour's by 0.03 m, and fit from scale
# 0.93 down. The review compares scales 1.00 to 0.80.
R2_MAX_HALF_WIDTH = 0.225
# Skin takes less occlusion, so the face does not go dark under the helmet.
AO_SKIN_SHARE = 0.35
AO_FLOOR = 0.3


def check(mesh: dict, name: str, height: float, half_width: float, part_count: int) -> list[str]:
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
    if abs(hi[1] - height) > 0.01:
        problems.append(f"height is {hi[1]:.3f}, not {height}")
    if max(abs(lo[0]), hi[0]) > half_width:
        problems.append(f"half width {max(abs(lo[0]), hi[0]):.3f} exceeds {half_width}")
    if set(np.unique(mesh["part"])) != set(range(part_count)):
        problems.append("not every animation part has vertices")
    return problems


def stats(mesh: dict, budget: tuple, part_names: list[str]) -> dict:
    lo, hi = mesh["pos"].min(axis=0), mesh["pos"].max(axis=0)
    return {
        "triangles": int(len(mesh["tris"])),
        "vertices": int(len(mesh["pos"])),
        "budget": list(budget),
        "in_budget": bool(budget[0] <= len(mesh["tris"]) <= budget[1]),
        "bounds_min": [round(float(v), 4) for v in lo],
        "bounds_max": [round(float(v), 4) for v in hi],
        "vertices_per_part": {
            name: int((mesh["part"] == p).sum()) for p, name in enumerate(part_names)
        },
    }


def add_ao(mesh: dict) -> None:
    """Bakes ambient occlusion into mesh["ao"], lighter on the face."""
    raw = ao.vertex_ao(mesh["pos"], mesh["nrm"], mesh["tris"])
    skin = np.zeros(len(mesh["pos"]), dtype=bool)
    for tri, name in zip(mesh["tris"], mesh["tri_name"]):
        if name in ("head", "eye", "brow"):
            skin[tri] = True
    shade = (1.0 - raw) * np.where(skin, AO_SKIN_SHARE, 1.0)
    mesh["ao"] = np.clip(1.0 - shade, AO_FLOOR, 1.0)


def r1_models() -> list[dict]:
    return [
        {
            "set": "r1",
            "key": name,
            "file": f"infantry_{name}",
            "build": lambda q=quality: parts.build_soldier(q),
            "budget": BUDGETS[name],
        }
        for name, quality in parts.QUALITIES.items()
    ]


def r2_models() -> list[dict]:
    out = []
    for key, name, stripe in (
        ("lite", "lite", 1.0),
        ("standard", "standard", 1.0),
        # The second review's test: the helmet stripe 15% narrower.
        ("standard_narrow", "standard", r2.STRIPE_NARROW),
    ):
        quality = r2.qualities(stripe)[name]
        out.append(
            {
                "set": "r2",
                "key": key,
                "file": f"infantry_r2_{key}",
                "build": lambda q=quality, s=stripe: r2.build_soldier(q, s),
                "budget": R2_BUDGETS[name],
            }
        )
    return out


def report_head() -> dict:
    return {
        "generator": "tools/art/build_infantry.py",
        "height": mat.HEIGHT,
        "waist_y": mat.WAIST_Y,
        "muzzle": [round(float(v), 4) for v in parts.muzzle_position()],
        "pivots": {mat.PART_NAMES[p]: list(v) for p, v in mat.PIVOTS.items()},
        "palette_srgb": mat.PALETTE_SRGB,
        "models": {},
        "r2": {
            "height": r2.HEIGHT,
            "waist_y": r2.WAIST_Y,
            "hip_y": r2.HIP_Y,
            "knee_y": r2.KNEE_Y,
            "shoulder_y": r2.SHOULDER_Y,
            "neck_y": r2.NECK_Y,
            "carry_pivot": list(r2.CARRY_PIVOT),
            "muzzle": [round(float(v), 4) for v in r2.muzzle_position()],
            "stripe_half": r2.STRIPE_HALF,
            "stripe_narrow": r2.STRIPE_NARROW,
            "parts": r2.PART_NAMES,
            "models": {},
        },
    }


def build_one(model: dict) -> tuple[dict, list[str], dict]:
    mesh = model["build"]()
    if model["set"] == "r2":
        problems = check(mesh, model["file"], r2.HEIGHT, R2_MAX_HALF_WIDTH, len(r2.PART_NAMES))
        info = stats(mesh, model["budget"], r2.PART_NAMES)
        if not problems:
            add_ao(mesh)
            info["ao_min"] = round(float(mesh["ao"].min()), 3)
    else:
        problems = check(mesh, model["file"], mat.HEIGHT, MAX_HALF_WIDTH, len(mat.PART_NAMES))
        info = stats(mesh, model["budget"], mat.PART_NAMES)
    return mesh, problems, info


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="prototypes/infantry/models")
    parser.add_argument("--no-export", action="store_true")
    parser.add_argument("--only", choices=("r1", "r2"), help="build one set; writes no stats file")
    args = parser.parse_args()
    out = Path(args.out)
    report = report_head()
    failed = False
    for model in r1_models() + r2_models():
        if args.only and model["set"] != args.only:
            continue
        mesh, problems, info = build_one(model)
        target = report["models"] if model["set"] == "r1" else report["r2"]["models"]
        target[model["key"]] = info
        note = "" if info["in_budget"] else f"  (outside budget {info['budget']})"
        print(f"{model['file']}: {info['triangles']} triangles, {info['vertices']} vertices{note}")
        for problem in problems:
            failed = True
            print(f"  error: {problem}", file=sys.stderr)
        if not args.no_export and not problems:
            import export_glb

            out.mkdir(parents=True, exist_ok=True)
            path = out / f"{model['file']}.glb"
            export_glb.export(mesh, path)
            info["glb_bytes"] = path.stat().st_size
    if not args.no_export and not failed and not args.only:
        import bpy

        report["bpy_version"] = bpy.app.version_string
        (out / "infantry_stats.json").write_text(json.dumps(report, indent="\t") + "\n")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
