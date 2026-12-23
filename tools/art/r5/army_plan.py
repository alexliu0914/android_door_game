"""Every shot of the army comparison, by set, rendered resumably.

  python army_plan.py list [--sets pitch,scale]                           # what exists, what is missing, minutes
  python army_plan.py render                                              # everything the sheets need; safe to restart
  python army_plan.py render --sets phone [--limit 3] [--only TEXT] [--force]

The three candidate combinations live in army_candidates.py. A shot's file name is its parameters, so
sets share pictures. Each picture's JSON names the scene code and soldier cache it was made with
(army.build_id); one made with others counts as outdated and is rendered again, and army_sheets.py
refuses it, so a sheet never compares two different scenes.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import army_candidates as cand
import army_math as am

HERE = Path(__file__).resolve().parent
OUT = HERE / "out" / "army"
SHOTS = Path(os.environ.get("ARMY_SHOTS", OUT / "shots"))  # another folder for tests

# Today's game: 32 degrees, one soldier drawn per real one, on its collision spot.
BASE = dict(count=300, pitch=32, scale=1.0, spacing_factor=1.0, shown=None, env="B", aspect="9:16", size=720, samples=24, squad_x=0.0)
FINAL = dict(size=1080, samples=40)
# Seconds of an idle 4-core machine: per million pixels and sample, and around each picture.
SECONDS_PER_MP_SAMPLE, SECONDS_EXTRA, SECONDS_SCENE = {"A": 0.6, "B": 1.7}, 9.0, 40.0
AT_WALL = 4.5  # further than the game lets the squad go; army_math.layout stops it at the limit


def candidate_shot(name: str, count: int, **extra) -> dict:
    return shot(**{**cand.settings(name, count), **extra})


def shot(**changes) -> dict:
    return {**BASE, **changes}


def seconds(s: dict, samples: int = 0) -> float:
    w, h = s["size"], s["size"] * (16 / 9 if s["aspect"] == "9:16" else 2316 / 1080)
    return SECONDS_PER_MP_SAMPLE[s["env"]] * w * h / 1e6 * (samples or s["samples"]) + SECONDS_EXTRA


def name(s: dict) -> str:
    size = "" if (s["size"], s["aspect"]) == (720, "9:16") else f"_{s['size']}{'x2316' if s['aspect'] == 'phone' and s['size'] == 1080 else '' if s['aspect'] == '9:16' else 'phone'}"
    if s.get("concept"):
        return f"{s['env']}_concept_n{s['count']}{size}"
    return f"{s['env']}_n{s['count']}_k{s['shown'] or s['count']}_p{s['pitch']}_m{round(s['scale'] * 100)}_s{round(s['spacing_factor'] * 100)}{'_wall' if s['squad_x'] else ''}{size}"


def sets() -> dict[str, list[tuple[str, dict]]]:
    """set name -> [(what varies, shot)]"""
    best, names = cand.BEST, tuple(cand.CHOICES)
    return {
        "counts": [(str(n), shot(count=n)) for n in (1, 10, 30, 100, 300)],
        "pitch": [(str(p), shot(pitch=p)) for p in (32, 40, 48, 55)],
        "scale": [(f"{m:.2f}", shot(scale=m)) for m in (0.80, 0.85, 0.90, 1.00)],
        "spacing": [(f"{f:.2f}", shot(spacing_factor=f)) for f in (1.0, 1.15, 1.30)],
        "spacing30": [(f"{f:.2f}", shot(count=30, spacing_factor=f)) for f in (1.0, 1.15, 1.30)],
        "shown": [(str(k), shot(shown=None if k == 300 else k)) for k in (300, 200, 150, 120, 100, 75)],
        "shown100": [("100", shot(count=100))] + [(str(k), shot(count=100, shown=k)) for k in (75, am.drawn_count(100, cand.CHOICES[best]["at_300"]), 50)],
        "env": [(f"{e} {n}", candidate_shot(best, n, env=e)) for n in (30, 300) for e in "AB"],
        "candidates": [("now", shot(**FINAL))] + [(k, candidate_shot(k, 300, **FINAL)) for k in names]
        + [("now wall", shot(squad_x=AT_WALL)), (f"{best} wall", candidate_shot(best, 300, squad_x=AT_WALL))],
        "candidates100": [("now", shot(count=100))] + [(k, candidate_shot(k, 100)) for k in names],
        "candidates_game": [("now", shot(env="A"))] + [(k, candidate_shot(k, 300, env="A")) for k in names],
        "beyond": [("now", shot(**FINAL)), (best, candidate_shot(best, 300, **FINAL)), ("beyond", shot(pitch=40, scale=1.25, shown=100, **FINAL))],
        "concept": [(f"game {n}", candidate_shot(best, n)) for n in (30, 150)] + [(f"concept {n}", shot(count=n, concept=True)) for n in (30, 150)],
        "phone": [(str(n), candidate_shot(best, n, **FINAL)) for n in (30, 100, 300)] + [("300 tall", candidate_shot(best, 300, aspect="phone", **FINAL))],
    }


def path(s: dict) -> Path:
    return SHOTS / f"{name(s)}.png"


def result(s: dict) -> dict | None:
    """The shot's measurements, or None while it has not been rendered."""
    j = path(s).with_suffix(".json")
    if not (j.exists() and path(s).exists()):
        return None
    data = json.loads(j.read_text())
    return data if "render_seconds" in data else None


def current_build() -> dict:
    import army

    return army.build_id()


def state(s: dict, build: dict) -> str:
    """'done', 'missing', 'draft' (fewer samples than planned) or 'outdated' (other scene or soldiers)."""
    data = result(s)
    if data is None:
        return "missing"
    if data.get("build") != build:
        return "outdated"
    return "done" if data["shot"]["samples"] >= s["samples"] else "draft"


def selected(names: str, only: str = "") -> list[dict]:
    table = sets()
    picked = {}
    for key in names.split(",") if names else table:
        for _, s in table[key]:
            if only in name(s):
                picked.setdefault(name(s), s)
    # One environment at a time, so its scene is built only once.
    return sorted(picked.values(), key=lambda s: s["env"])


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("what", choices=["list", "render"])
    ap.add_argument("--sets", default="", help="comma separated; default all")
    ap.add_argument("--only", default="", help="only shots whose name contains this")
    ap.add_argument("--limit", type=int, default=0, help="stop after this many new pictures")
    ap.add_argument("--samples", type=int, default=0, help="quick test pictures; they count as drafts, not as done")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--old-cache", action="store_true", help="render although the part modules are newer than the soldier cache")
    a = ap.parse_args()
    shots, build = selected(a.sets, a.only), current_build()
    states = {name(s): state(s, build) for s in shots}
    todo = [s for s in shots if a.force or states[name(s)] not in (("done", "draft") if a.samples else ("done",))][: a.limit or None]
    if a.what == "list":
        for k, v in states.items():
            print(f"{v:9}{k}")
    minutes = (sum(seconds(s, a.samples) for s in todo) + SECONDS_SCENE * len({s["env"] for s in todo})) / 60
    print(f"PLAN: {len(shots)} shots in the chosen sets, {len(todo)} to render, about {minutes:.0f} minutes on an idle 4-core machine; build {build}", flush=True)
    if a.what == "list" or not todo:
        return
    import army
    import army_proto

    if json.loads(army_proto.cache_path("preview").with_suffix(".json").read_text())["source_mtime"] + 1 < army_proto.sources_newest() and not a.old_cache:
        raise SystemExit("The soldier cache is older than the part modules. Run 'python army.py cache' first, or add --old-cache.")
    for i, s in enumerate(todo):
        print(f"[{i + 1}/{len(todo)}] {name(s)}", flush=True)
        army.render_shot(**{**s, **({"samples": a.samples} if a.samples else {})}, out=str(path(s)))


if __name__ == "__main__":
    main()
