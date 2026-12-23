"""What each combination of camera pitch, drawn soldiers, model size and spacing leaves visible.

  python army_scan.py [--jobs 3]       # writes out/army/scan.json and candidates.json, prints the table; no rendering
  python army_scan.py --exact          # the fast count against a real render: 300 men, 120 and the best number drawn; exact.json

Uses army_measure's z-buffer on a 720x1280 picture, with the soldiers of the preview cache. Pitch and
drawn number are swept independently, so each can be judged with the other held still.
"""
from __future__ import annotations

import argparse
import json
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import army_candidates as cand
import army_math as am

OUT = Path(__file__).resolve().parent / "out" / "army"
PITCHES, DRAWN, SCALES = (32, 40, 48, 55), (75, 100, 120, 150, 200, 300), (0.80, 0.85, 0.90, 1.00)
KEYS = ("count", "pitch", "drawn", "scale", "spacing")
_points: dict = {}


def jobs() -> list[tuple]:
    """(real, pitch, drawn, scale, spacing factor), one variable at a time apart from pitch x drawn."""
    out = [(300, p, d, 1.0, 1.0) for p in PITCHES for d in DRAWN]
    out += [(300, p, d, s, 1.0) for p in (32, 40) for d in (150, 300) for s in SCALES[:-1]]
    out += [(300, 32, d, 1.0, f) for d in (150, 300) for f in (1.15, 1.30)]
    out += [(300, 40, 100, 1.25, 1.0)]  # 'beyond'
    out += [(100, p, d, 1.0, 1.0) for p in (32, 40) for d in (50, 53, 60, 61, 75, 100)]
    out += [(n, p, n, 1.0, f) for n in (10, 30) for p in (32, 40) for f in (1.0, 1.15, 1.30)]
    for c in cand.CHOICES.values():  # the rule at every size between, at the candidate's own settings
        out += [(n, c["pitch"], am.drawn_count(n, c["at_300"]), c["scale"], am.small_spread(n, c["at_30"])) for n in cand.RULE_SIZES]
    return list(dict.fromkeys(out))


def measure(job: tuple) -> dict:
    import army_measure
    import army_proto

    count, pitch, drawn_n, scale, spacing = job
    if not _points:
        _points["points"] = army_proto.load_points("preview")
        stats = json.loads(army_proto.cache_path("preview").with_suffix(".json").read_text())
        _points["area"] = [v["area"] for v in stats["variants"]]
    real, drawn, phase, info = am.layout(count, None if drawn_n >= count else drawn_n, spacing)
    cam = am.Camera((720, 1280), pitch)
    cam.pull = cam.pull_to(real, spacing)
    placed = [((float(x), float(z)), int(v)) for (x, z), v in zip(drawn, phase)]
    v = army_measure.visibility(_points["points"], _points["area"], [], cam, placed, [], scale, OUT / "none", "splat")
    share, height = v["class_share_of_army_pixels"], army_measure.screen_heights(_points["points"], cam, float(real[:, 1].max()), scale)
    return {**dict(zip(KEYS, job)), "visible_mean": v["visible_share"]["mean"], "visible_min": v["visible_share"]["min"],
            "cape_visible": v["parts"]["cape"]["visible_share"], "cape_px": v["parts"]["cape"]["pixels_per_soldier"],
            "pack_visible": v["parts"]["pack"]["visible_share"], "legs_visible": v["parts"]["trousers"]["visible_share"],
            "helmet_share_of_army": round(share["helmet"] + share["stripe"], 3), "height_px_1080": round(height["middle"]["height_px"] * 1.5, 1),
            "army_share_of_screen": v["army_share_of_screen"], **info, "real_to_nearest_drawn": am.nearest(real, drawn)}


def scan(workers: int) -> dict:
    import army

    with ProcessPoolExecutor(workers) as pool:
        rows = list(pool.map(measure, jobs()))
    data = {"build": army.build_id(), "picture": [720, 1280], "rows": rows,
            "overflow_300_real": {f"{d}_{f:g}": am.overflow(300, d if d < 300 else None, f) for d in DRAWN for f in (1.0, 1.15, 1.30)},
            "churn": {str(d): am.churn(d) for d in (120, 150, 200)}}
    (OUT / "scan.json").write_text(json.dumps(data, indent=1))
    print("real pitch drawn scale space | seen mean min | cape seen px | pack legs | height | army of screen | front row edge")
    for r in rows:
        print(f"{r['count']:4} {r['pitch']:4} {r['drawn']:5} {r['scale']:5.2f} {r['spacing']:5.2f} | {r['visible_mean']:.2f} {r['visible_min']:.2f} | {r['cape_visible']:.2f} {r['cape_px']:5.0f} | "
              f"{r['pack_visible']:.2f} {r['legs_visible']:.2f} | {r['height_px_1080']:5.1f} | {r['army_share_of_screen']:.3f} | {r['front_row_drawn'][1]:.2f} {r['front_edge_error_mean_m']:.2f}")
    return data


def exact(out: Path = OUT) -> dict:
    """Both ways of counting on the same soldiers and camera."""
    import army

    rows = []
    best = cand.CHOICES[cand.BEST]
    for drawn, pitch in dict.fromkeys(((120, 32), (best["at_300"], best["pitch"]))):
        got = {}
        for method in ("splat", "cycles"):
            r = army.render_shot(300, pitch, shown=drawn, env="A", picture=False, method=method, out=str(out / f"exact_{drawn}_{pitch}_{method}.png"))
            v = r["visibility"]
            got[method] = {"body": v["visible_share"]["mean"], "worst_soldier": v["visible_share"]["min"], **{k: p["visible_share"] for k, p in v["parts"].items()}}
        rows.append({"count": 300, "drawn": drawn, "pitch": pitch, "fast": got["splat"], "exact": got["cycles"],
                     "difference": {k: round(got["splat"][k] - got["cycles"][k], 3) for k in got["splat"]}})
        print(json.dumps(rows[-1], indent=1))
    data = {"build": army.build_id(), "rows": rows}
    (out / "exact.json").write_text(json.dumps(data, indent=1))
    return data


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jobs", type=int, default=3)
    ap.add_argument("--exact", action="store_true")
    a = ap.parse_args()
    if a.exact:
        exact()
    else:
        cand.write(scan(a.jobs))


if __name__ == "__main__":
    main()
