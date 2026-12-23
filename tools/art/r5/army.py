"""The army in the game's view, for composition tests.

  python army.py cache [--lod preview|full]                    # rebuild the soldiers from the current parts
  python army.py shot --count 300 --env B --pitch 32 --scale 0.9 --spacing 1.0 --shown 150 --out out/army/x.png
  python army.py shot --count 300 --shown 150 --squad-x 4.5 --out out/army/wall.png            # pressed against the wall
  python army.py check                                         # camera, layout, overflow and churn arithmetic

render_shot() writes the picture and a JSON of measurements beside it. Soldiers are objects that
share four meshes (true instances); nothing of the real game is changed.
"""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import sys
import time
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import army_concept  # noqa: E402
import army_env  # noqa: E402
import army_math as am  # noqa: E402
import army_measure  # noqa: E402
import army_proto  # noqa: E402

OUT = HERE / "out" / "army"
ASPECTS = {"9:16": (9, 16), "phone": (1080, 2316)}
_state: dict = {}


def frame_size(aspect: str = "9:16", width: int = 720) -> tuple[int, int]:
    w, h = ASPECTS[aspect]
    return width, round(width * h / w)


def _code(module: str) -> str:
    """A module's code without comments, so a reworded comment does not outdate every picture."""
    return ast.dump(ast.parse((HERE / f"{module}.py").read_text()))


def build_id(lod: str = "preview") -> dict:
    """Which scene code and which soldiers a picture shows. Only pictures with the same id may be compared."""
    stats = army_proto.cache_path(lod).with_suffix(".json")
    code = "".join(_code(m) for m in ("army", "army_env", "army_shapes", "army_math", "army_measure", "army_concept"))
    return {"scene": hashlib.sha1(code.encode()).hexdigest()[:6], "soldiers": hashlib.sha1(stats.read_bytes()).hexdigest()[:6] if stats.exists() else "none", "lod": lod}


def _scene(env: str, lod: str) -> dict:
    """Builds the environment and loads the soldiers once per (env, lod); later shots reuse it."""
    if _state.get("key") == (env, lod):
        return _state
    if not army_proto.cache_path(lod).exists():
        army_proto.build_cache(lod)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    cy = scene.cycles
    cy.device, cy.use_denoising, cy.denoiser = "CPU", True, "OPENIMAGEDENOISE"
    cy.use_adaptive_sampling = False
    cy.max_bounces, cy.diffuse_bounces, cy.glossy_bounces, cy.transmission_bounces, cy.transparent_max_bounces = 4, 2, 2, 2, 8
    cy.caustics_reflective = cy.caustics_refractive = False
    cy.sample_clamp_indirect = 4.0
    cy.blur_glossy = 1.0
    scene.render.use_persistent_data = True
    scene.render.resolution_percentage = 100
    flags = army_env.build(env)
    meshes, stats = army_proto.load(lod)
    data = bpy.data.cameras.new("ArmyCamera")
    data.sensor_fit, data.angle = "HORIZONTAL", np.radians(am.FOV)
    data.clip_start, data.clip_end = 0.1, 2500.0
    cam = bpy.data.objects.new("ArmyCamera", data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    _state.clear()
    _state.update(key=(env, lod), flags=flags, meshes=meshes, stats=stats, camera=cam, soldiers=[], props=[], points=army_proto.load_points(lod))
    return _state


def _place(state: dict, drawn: np.ndarray, phase: np.ndarray, scale: float) -> list:
    """Soldiers on the drawn positions, sharing the prototype meshes."""
    for o in state["soldiers"]:
        bpy.data.objects.remove(o, do_unlink=True)
    state["soldiers"], placed = [], []
    for o in state["props"]:
        bpy.data.objects.remove(o, do_unlink=True)
    state["props"] = []
    for i, (x, z) in enumerate(drawn):
        v = int(phase[i])
        o = bpy.data.objects.new(f"Soldier{i:03d}", state["meshes"][v])
        o.matrix_world = Matrix.Translation(army_env.g(x, 0.0, z)) @ Matrix.Diagonal((scale, scale, scale, 1.0))
        o.pass_index = i + 1
        if not state["flags"]["soldier_shadow"]:
            o.visible_shadow = o.visible_diffuse = o.visible_glossy = False
        bpy.context.scene.collection.objects.link(o)
        state["soldiers"].append(o)
        placed.append(((float(x), float(z)), v))
    return placed


def render_shot(count: int = 300, pitch: float = 32.0, scale: float = 1.0, spacing_factor: float = 1.0, shown: int | None = None,
                env: str = "B", aspect: str = "9:16", size: int = 720, samples: int = 24, out: str = "", measure: bool = True,
                picture: bool = True, lod: str = "preview", method: str = "splat", tracers: bool = True, concept: bool = False,
                squad_x: float = 0.0) -> dict:
    """Renders one shot. size is the picture's width in pixels. Returns the measurements, which
    are also written next to the picture as .json. concept=True copies the concept picture's camera
    and arrangement for this count; pitch, scale and shown then come from the fit. squad_x moves the
    squad sideways as far as the game allows; the camera stays, as in the game."""
    t0 = time.time()
    out = Path(out) if out else OUT / f"n{count}_p{pitch:g}_m{scale:g}_s{spacing_factor:g}_k{shown or count}_{env}.png"
    out = out.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    state = _scene(env, lod)
    wh = frame_size(aspect, size)
    if concept:
        f = army_concept.fit()
        pitch, scale, real = f["pitch"], f["scale"], am.slots(count)
        drawn, read = army_concept.layout(count, f)
        phase, info = np.array(am.phases())[: len(drawn)], {"read_off_the_picture": read, "fit": f}
        camera = army_concept.camera(wh, f)
    else:
        real, drawn, phase, info = am.layout(count, shown, spacing_factor, squad_x)
        camera = am.Camera(wh, pitch)
    half, rear = float(np.ptp(drawn[:, 0])) / 2, float(drawn[:, 1].max())
    middle, depth = float(drawn[:, 0].max()) - half, float(real[:, 1].max())
    if not concept:
        camera.pull = camera.pull_to(real, spacing_factor)
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = wh
    scene.cycles.samples = samples
    scene.render.film_transparent = False
    im = scene.render.image_settings
    im.file_format, im.color_mode, im.color_depth = "PNG", "RGB", "8"
    state["camera"].matrix_world = Matrix(camera.matrix())
    state["camera"].data.angle = 2 * float(np.arctan(camera.tan_x))
    # Blender counts the shift in sensor widths and moves the frame, not the picture.
    state["camera"].data.shift_x = -getattr(camera, "shift", 0.0)
    placed = _place(state, drawn, phase, scale)
    if tracers and env == "B":
        front = float(drawn[:, 1].min())
        state["props"] = army_env.tracers(max(half * (0.6 if concept else 1.0), 0.3), min(2 + count // 5, 12), front, scale, centre=middle)
    for o in bpy.data.objects:
        if o.name.split(".")[0] == "Bot":
            o.hide_render = concept
    if concept and env == "B":
        state["props"] += army_env.concept_frame(camera)
    bpy.context.view_layer.update()
    bounds = [np.array(v["bounds"]) for v in state["stats"]["variants"]]

    corners = camera.project([(middle - half, 0, 0), (middle + half, 0, 0), (0, 0, 0), (0, 0, rear)])
    result = {
        "build": build_id(lod),
        "shot": {"soldiers": count, "drawn": len(drawn), "pitch": pitch, "model_scale": scale, "spacing_factor": spacing_factor, "env": env, "concept": concept, "squad_x": info.get("squad_x", 0.0),
                 "aspect": aspect, "size": list(wh), "samples": samples, "lod": lod},
        "camera": {"position_game": [round(float(v), 3) for v in camera.origin], "rest_game": [round(float(v), 3) for v in camera.rest], "pull": round(float(camera.pull), 3),
                   "pitch": pitch, "fov_horizontal": round(float(2 * np.degrees(np.arctan(camera.tan_x))), 2), "fov_vertical": round(float(2 * np.degrees(np.arctan(camera.tan_y))), 2),
                   "front_row_screen_y": round(float(corners[2, 1] / wh[1]), 4), "rear_row_screen_y": round(float(corners[3, 1] / wh[1]), 4)},
        "formation": {"half_width": round(half, 3), "depth": round(rear, 3), "real_half_width": round(float(np.ptp(real[:, 0])) / 2, 3), "real_depth": round(depth, 3),
                      "front_width_share_of_screen": round(float((corners[1, 0] - corners[0, 0]) / wh[0]), 4), **info},
        "drawn_to_nearest_real": am.nearest(drawn, real), "real_to_nearest_drawn": am.nearest(real, drawn),
        "screen_height": army_measure.screen_heights(state["points"], camera, rear if concept else depth, scale),
        "triangles": {"per_soldier": [v["triangles"] for v in state["stats"]["variants"]], "per_soldier_full": [v["triangles_full"] for v in state["stats"]["variants"]]},
    }
    if picture:
        t1, c1 = time.time(), time.process_time()
        scene.render.filepath = str(out)
        bpy.ops.render.render(write_still=True)
        result["render_seconds"] = round(time.time() - t1, 1)
        # CPU seconds / 4 is the time on the idle 4-core machine; the wall time depends on neighbours.
        result["render_cpu_seconds"] = round(time.process_time() - c1, 1)
    if measure:
        t1 = time.time()
        result["visibility"] = army_measure.visibility(state["points"], [v["area"] for v in state["stats"]["variants"]], state["soldiers"], camera, placed, bounds, scale, out.with_suffix(".id"), method)
        result["measure_seconds"] = round(time.time() - t1, 1)
    result["total_seconds"] = round(time.time() - t0, 1)
    out.with_suffix(".json").write_text(json.dumps(result, indent=1))
    print(f"SHOT {out.name}: render {result.get('render_seconds')} s (cpu {result.get('render_cpu_seconds')} s), measure {result.get('measure_seconds')} s, total {result['total_seconds']} s", flush=True)
    return result


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("what", choices=["cache", "shot", "check"])
    ap.add_argument("--lod", default="preview", choices=["preview", "full"])
    ap.add_argument("--mode", default="hold", help="run_cycle mode of the soldiers (cache)")
    ap.add_argument("--count", type=int, default=300)
    ap.add_argument("--pitch", type=float, default=32.0)
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--spacing", type=float, default=1.0)
    ap.add_argument("--shown", type=int, default=None)
    ap.add_argument("--squad-x", type=float, default=0.0, help="squad centre, metres right of the lane's middle; 4.5 = against the wall")
    ap.add_argument("--env", default="B", choices=["A", "B"])
    ap.add_argument("--aspect", default="9:16", choices=list(ASPECTS))
    ap.add_argument("--width", type=int, default=720)
    ap.add_argument("--samples", type=int, default=24)
    ap.add_argument("--method", default="splat", choices=["splat", "cycles"], help="how visibility is measured")
    ap.add_argument("--no-tracers", action="store_true", help="env B without the warm bullets")
    ap.add_argument("--concept", action="store_true", help="the concept picture's camera and arrangement (30 or 150)")
    ap.add_argument("--no-picture", action="store_true")
    ap.add_argument("--no-measure", action="store_true")
    ap.add_argument("--out", default="")
    a = ap.parse_args()
    if a.what == "cache":
        army_proto.build_cache(a.lod, a.mode)
    elif a.what == "check":
        am.check()
    else:
        render_shot(a.count, a.pitch, a.scale, a.spacing, a.shown, a.env, a.aspect, a.width, a.samples, a.out, not a.no_measure,
                    not a.no_picture, a.lod, a.method, not a.no_tracers, a.concept, a.squad_x)


if __name__ == "__main__":
    main()
