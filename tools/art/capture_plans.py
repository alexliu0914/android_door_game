"""Writes the capture plans of P4-A6.0-R2 for prototypes/infantry/capture_cli.gd.

    python tools/art/capture_plans.py <out_dir>

One JSON file per run of the engine: stills.json and one per video clip. A plan is a list of
steps; each sets stage properties ("set"), calls stage methods ("call"), then saves one picture
("shot") or records "frames" frames of the current "clip".
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

R2, R1, BLOCK = 0, 1, 2
LITE, STANDARD = 0, 1
IDLE, RUN, SHOOT, RUN_SHOOT = 0, 1, 2, 3
LIGHT_A, LIGHT_B, LIGHT_C = 0, 1, 2
SCALES = (1.0, 0.9, 0.85, 0.8)
COUNTS = (1, 10, 30, 100, 150, 300)
# Close-up cameras: degrees about the soldier (0 faces it), metres away, metres up.
FRONT_34 = [35, 1.45, 0.62]
FRONT = [0, 1.45, 0.5]
SIDE = [90, 1.45, 0.5]
BACK_34 = [150, 1.45, 0.95]
BACK_HIGH = [180, 1.3, 1.15]
# The scale the second review asked to be looked at first; also the one the stripe is judged at.
CANDIDATE_SCALE = 0.85


def scale_tag(scale: float) -> str:
    return f"{round(scale * 100):03d}"


def _base(model: int = R2, light: int = LIGHT_B) -> dict:
    """Every still starts from the same state, so the order of the shots does not matter."""
    return {
        "set": {
            "model": model,
            "anim": IDLE,
            "pose": -1,
            "closeup": False,
            "sway": False,
            "narrow_stripe": False,
            "model_scale": 1.0,
            "orbit_speed": 0,
        },
        "call": [["set_quality", STANDARD], ["set_lighting", light]],
    }


def _close(name: str, orbit: list, **extra) -> dict:
    step = {"set": {"closeup": True, "orbit": orbit}, "shot": name}
    step["set"].update(extra.pop("set", {}))
    step.update(extra)
    return step


def _army(name: str, count: int, **extra) -> dict:
    """The game camera on a running, shooting army, 12 frames in so the phases have spread."""
    step = {"call": [["set_count", count]], "snap": True, "wait": 12, "shot": name}
    step["set"] = {"closeup": False, "anim": RUN_SHOOT}
    step["set"].update(extra.pop("set", {}))
    step["call"] = extra.pop("call", []) + step["call"]
    step.update(extra)
    return step


def stills() -> list[dict]:
    plan = [_base(), {"call": [["set_count", 1]], "snap": True}]
    for pose, tag in ((0, "carry"), (1, "aim")):
        for orbit, view in ((FRONT_34, "34"), (FRONT, "front"), (SIDE, "side")):
            plan.append(_close(f"pose_{tag}_{view}", orbit, set={"pose": pose}))
    plan.append({"set": {"pose": -1}})
    for quality, tag in ((LITE, "lite"), (STANDARD, "standard")):
        plan.append(_close(f"close_front_{tag}", FRONT_34, call=[["set_quality", quality]]))
        plan.append(_close(f"close_back_{tag}", BACK_34))
    plan.append({"call": [["set_quality", STANDARD]]})
    for narrow, tag in ((False, "wide"), (True, "narrow")):
        plan.append(_close(f"stripe_{tag}_back", BACK_HIGH, set={"narrow_stripe": narrow}))
    plan.append({"set": {"narrow_stripe": False}})
    for light, tag in ((LIGHT_A, "a"), (LIGHT_B, "b"), (LIGHT_C, "c")):
        plan.append(_close(f"light_{tag}_front", FRONT_34, call=[["set_lighting", light]]))
        plan.append(_close(f"light_{tag}_back", BACK_34))
    for light, tag in ((LIGHT_A, "a"), (LIGHT_B, "b"), (LIGHT_C, "c")):
        plan.append(_army(f"light_{tag}_30", 30, call=[["set_lighting", light]]))
    plan += _scale_matrix()
    plan.append(_base())
    plan.append({"set": {"model_scale": CANDIDATE_SCALE}})
    plan.append(_army("shadow_off_100", 100))
    plan.append(_army("shadow_on_100", 100, set={"shadow": True}))
    plan.append({"set": {"shadow": False}, "call": [["set_lighting", LIGHT_C]]})
    for narrow, tag in ((False, "wide"), (True, "narrow")):
        plan.append(_army(f"stripe_{tag}_300", 300, set={"narrow_stripe": narrow}))
    # R1 against R2 as the game would show them: its light, full size.
    for model, tag in ((R1, "r1"), (R2, "r2")):
        plan.append(_base(model, LIGHT_A))
        for count in (1, 30, 300):
            plan.append(_army(f"{tag}_game_{count}", count))
    plan.append(_base(BLOCK, LIGHT_A))
    plan.append(_army("block_game_300", 300))
    return plan


def _scale_matrix() -> list[dict]:
    """Every scale at every army size, under Lighting C, for the raw folder and pictures 9-11."""
    plan = [_base(R2, LIGHT_C)]
    for scale in SCALES:
        plan.append({"set": {"model_scale": scale}})
        for count in COUNTS:
            plan.append(_army(f"scale_{scale_tag(scale)}_{count}", count))
    return plan


def _clip(name: str, model: int, light: int, scale: float, count: int, **state) -> list[dict]:
    start = _base(model, light)
    start["set"].update({"model_scale": scale, **state})
    start["call"].append(["set_count", count])
    start.update({"snap": True, "clip": name})
    return [start]


def turntable() -> list[dict]:
    plan = _clip("turntable", R2, LIGHT_C, 1.0, 1, closeup=True, orbit=[0, 1.5, 0.6], orbit_speed=36)
    return plan + [{"frames": 300}]


def run_close(model: int, name: str) -> list[dict]:
    # R1 has only the game's light, so both run under it.
    plan = _clip(name, model, LIGHT_A, 1.0, 1, closeup=True, orbit=[75, 1.5, 0.5], anim=RUN)
    return plan + [{"frames": 120}, {"set": {"orbit": [20, 1.5, 0.6]}, "frames": 120}]


def actions() -> list[dict]:
    plan = _clip("actions", R2, LIGHT_C, 1.0, 1, closeup=True, orbit=[40, 1.5, 0.55])
    plan += [
        {"frames": 60},
        {"set": {"anim": SHOOT}, "frames": 90},
        {"set": {"anim": IDLE}, "frames": 30},
        {"set": {"anim": RUN}, "frames": 75},
        {"set": {"anim": RUN_SHOOT}, "frames": 90},
    ]
    for _ in range(3):
        plan.append({"call": [["flash", 0.15]], "frames": 20})
    return plan


def growth() -> list[dict]:
    plan = _clip("growth", R2, LIGHT_C, CANDIDATE_SCALE, 1, anim=RUN)
    plan.append({"frames": 60})
    for count in COUNTS[1:]:
        plan.append({"call": [["set_count", count]], "frames": 60})
    return plan


def army() -> list[dict]:
    plan = _clip("army", R2, LIGHT_C, CANDIDATE_SCALE, 300, anim=RUN)
    plan += [
        {"frames": 75},
        {"set": {"sway": True}, "frames": 120},
        {"set": {"anim": RUN_SHOOT}, "frames": 120},
        {"call": [["remove_scattered", 40], ["flash", 0.12]], "frames": 45},
        {"call": [["remove_scattered", 60], ["flash", 0.12]], "frames": 45},
        {"set": {"anim": RUN}, "frames": 60},
    ]
    return plan


def army_compare(model: int, name: str) -> list[dict]:
    plan = _clip(name, model, LIGHT_A, 1.0, 300, anim=RUN_SHOOT)
    return plan + [{"frames": 90}, {"set": {"sway": True}, "frames": 150}]


PLANS = {
    "stills": stills,
    "turntable": turntable,
    "run_r1": lambda: run_close(R1, "run_r1"),
    "run_r2": lambda: run_close(R2, "run_r2"),
    "actions": actions,
    "growth": growth,
    "army": army,
    "army_r1": lambda: army_compare(R1, "army_r1"),
    "army_r2": lambda: army_compare(R2, "army_r2"),
}


def main() -> int:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, make in PLANS.items():
        (out / f"{name}.json").write_text(json.dumps(make(), indent="\t") + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
