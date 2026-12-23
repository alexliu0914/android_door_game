"""The R2 infantry soldier (P4-A6.0-R2): a stockier, rounder take on infantry_parts.py after the
first art review. Same helmet size, thicker body, arms and rifle, shorter legs with a knee, a
higher backpack. Built standing in the aiming pose; the vertex shader turns the arms and rifle
into the carrying pose.

Besides the R1 vertex data every vertex has a second weight (legs: 0 above the knee, 1 below), a
gloss flag (helmet) and, added by build_infantry.py, ambient occlusion.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

import infantry_prims as prims
from infantry_materials import PART_ARMS, PART_HEAD, PART_LEG_L, PART_LEG_R, PART_TORSO, linear_color
from infantry_prims import MeshBuilder, vec

PART_PACK = 5  # moves with the torso and bounces a little on its own
PART_NAMES = ["torso", "leg_l", "leg_r", "arms", "head", "pack"]

# R1 is 0.9 m: the legs are 0.035 m shorter and nothing else grew to make up for it.
HEIGHT = 0.865
HIP_Y = 0.255
KNEE_Y = 0.165
WAIST_Y = 0.25
SHOULDER_Y = 0.435
NECK_Y = 0.48
BOOT_TOP = 0.095
LEG_X = 0.078
SHOULDER_X = 0.166
HEAD_C = vec(0.0, 0.6, 0.0)
HEAD_R = 0.13
# The helmet is R1's, 0.04 m lower.
DOME_C = vec(0.0, 0.65, 0.0)
DOME_R = vec(0.18, 0.215, 0.205)
STRIPE_HALF = 0.04
STRIPE_NARROW = 0.85
DOME_FRONT_DEG = -4.0
DOME_BACK_DEG = 196.0
EAR_Y = 0.625
EAR_R = 0.07
EAR_OUT = 0.205
# The rifle is built pointing forward (-z) around its grip. Short and fat: its muzzle is no
# further forward than R1's, so it stays clear of the backpacks in the row ahead.
GUN_GRIP = vec(0.05, 0.345, -0.15)
GUN_PITCH = math.radians(3.0)
MUZZLE_LOCAL = vec(0.0, 0.03, -0.255)
# The point the arms and rifle turn about to reach the carrying pose (x, z), for the shader.
CARRY_PIVOT = (0.0, -0.13)


@dataclass(frozen=True)
class Quality:
    name: str
    dome_fracs: tuple[float, ...]
    dome_arcs: int
    ear_segs: int
    ear_inner: bool
    head_segs: int
    head_lats: tuple[float, ...]
    eye_sides: int
    brows: bool
    torso_segs: int
    fittings: bool  # belt, buckle, shoulder straps, pack buckles
    bevel: float  # 0 leaves the boxes square
    limb_segs: int
    barrel_segs: int
    gun_extras: bool


def qualities(stripe: float = 1.0) -> dict[str, Quality]:
    s = STRIPE_HALF * stripe / DOME_R[0]
    return {
        "lite": Quality(
            name="lite",
            dome_fracs=(-1.0, -0.74, -s, s, 0.74, 1.0),
            dome_arcs=6,
            ear_segs=6,
            ear_inner=False,
            head_segs=6,
            head_lats=(-55.0, -8.0, 38.0),
            eye_sides=4,
            brows=True,
            torso_segs=6,
            fittings=False,
            bevel=0.0,
            limb_segs=5,
            barrel_segs=4,
            gun_extras=False,
        ),
        "standard": Quality(
            name="standard",
            dome_fracs=(-1.0, -0.9, -0.62, -s, s, 0.62, 0.9, 1.0),
            dome_arcs=10,
            ear_segs=8,
            ear_inner=True,
            head_segs=8,
            head_lats=(-62.0, -28.0, 5.0, 38.0),
            eye_sides=6,
            brows=True,
            torso_segs=8,
            fittings=True,
            bevel=1.0,
            limb_segs=6,
            barrel_segs=6,
            gun_extras=True,
        ),
    }


def _torso_weight(pos: np.ndarray) -> np.ndarray:
    return (pos[:, 1] - WAIST_Y) / (SHOULDER_Y - WAIST_Y)


def _leg_weight(pos: np.ndarray) -> np.ndarray:
    return (HIP_Y - pos[:, 1]) / HIP_Y


def _shin_weight(pos: np.ndarray) -> np.ndarray:
    """0 above the knee, 1 below it; the ring on the knee itself bends half way."""
    return np.clip((KNEE_Y - pos[:, 1]) / 0.04 + 0.5, 0.0, 1.0)


def _face_colors(prim, pick) -> np.ndarray:
    pos, tris = prim
    return np.array([pick(c) for c in pos[tris].mean(axis=1)])


def _dome_ring(frac: float, arcs: int) -> np.ndarray:
    scale = math.sqrt(max(1.0 - frac * frac, 0.0))
    half = arcs // 2
    front = np.linspace(DOME_FRONT_DEG, 90.0, half + 1)
    back = np.linspace(90.0, DOME_BACK_DEG, arcs - half + 1)
    t = np.radians(np.concatenate([front, back[1:]]))
    x = np.full_like(t, DOME_C[0] + frac * DOME_R[0])
    y = DOME_C[1] + DOME_R[1] * scale * np.sin(t)
    z = DOME_C[2] - DOME_R[2] * scale * np.cos(t)
    return np.stack([x, y, z], axis=1)


def add_helmet(b: MeshBuilder, q: Quality, stripe: float) -> None:
    blue, light, white = (linear_color(n) for n in ("helmet", "helmet_light", "stripe"))
    rings = [_dome_ring(f, q.dome_arcs) for f in q.dome_fracs]
    dome = prims.loft(rings, closed=False)
    stripe_x = STRIPE_HALF * stripe - 1e-4
    colors = _face_colors(dome, lambda c: white if abs(c[0]) < stripe_x else blue)
    b.add(dome, colors, PART_HEAD, smooth=180.0, name="helmet_dome", gloss=1.0)

    inner = rings[1:-1]
    edge = np.array([r[0] for r in inner] + [r[-1] for r in reversed(inner)])
    out = edge - DOME_C
    out[:, 1] = 0.0
    out /= np.linalg.norm(out, axis=1, keepdims=True)
    down = vec(0.0, -1.0, 0.0)
    # A rolled lip all round, pulled out into a short peak over the face.
    peak = (1.0 + 0.9 * np.clip(-out[:, 2], 0.0, 1.0))[:, None]
    loops = [edge, edge + out * 0.03 * peak + down * 0.016, edge - out * 0.03 + down * 0.024]
    b.add(prims.loft(loops, closed=True), light, PART_HEAD, smooth=50.0, name="helmet_brim")

    for side in (-1.0, 1.0):
        axis = vec(side, 0.0, 0.0)
        base = vec(side * 0.15, EAR_Y, 0.01)
        tip = vec(side * (EAR_OUT - (0.012 if q.ear_inner else 0.0)), EAR_Y, 0.01)
        cup = [prims.ring(p, axis, EAR_R, EAR_R, q.ear_segs) for p in (base, tip)]
        if q.ear_inner:
            # A chamfered rim, so the cup reads as a round pad.
            mid = vec(side * (EAR_OUT - 0.03), EAR_Y, 0.01)
            cup = [cup[0], prims.ring(mid, axis, EAR_R, EAR_R, q.ear_segs)]
            cup.append(prims.ring(tip, axis, EAR_R * 0.8, EAR_R * 0.8, q.ear_segs))
        b.add(
            prims.loft(cup, cap_end=True), blue, PART_HEAD, smooth=40.0, name="ear_cup", gloss=1.0
        )
        if q.ear_inner:
            cap = vec(side * EAR_OUT, EAR_Y, 0.01)
            disc = prims.ring(cap, axis, EAR_R * 0.62, EAR_R * 0.62, q.ear_segs)
            b.add(prims.fan(disc, axis), light, PART_HEAD, name="ear_disc")


def _on_face(x: float, y: float, lift: float) -> np.ndarray:
    dx, dy = x - HEAD_C[0], y - HEAD_C[1]
    z = math.sqrt(max(HEAD_R * HEAD_R - dx * dx - dy * dy, 0.0))
    return vec(x, y, HEAD_C[2] - z - lift)


def add_head(b: MeshBuilder, q: Quality) -> None:
    skin, dark = linear_color("skin"), linear_color("eye")
    up = vec(0.0, 1.0, 0.0)
    rings = []
    for lat in q.head_lats:
        a = math.radians(lat)
        r = HEAD_R * math.cos(a)
        rings.append(
            prims.ring(HEAD_C + up * HEAD_R * math.sin(a), up, r, r, q.head_segs, math.pi / q.head_segs)
        )
    head = prims.loft(rings, cap_start=True)
    colors = _face_colors(head, lambda c: dark if c[2] > 0.035 else skin)
    b.add(head, colors, PART_HEAD, smooth=180.0, name="head")
    front = vec(0.0, 0.0, -1.0)
    for side in (-1.0, 1.0):
        turn = math.pi / q.eye_sides if q.eye_sides % 4 == 0 else 0.0
        t = np.arange(q.eye_sides) * (math.tau / q.eye_sides) + turn
        eye_y = HEAD_C[1] - 0.042
        eye = [
            _on_face(side * 0.052 + 0.021 * math.cos(a), eye_y + 0.036 * math.sin(a), 0.004)
            for a in t
        ]
        b.add(prims.fan(np.array(eye), front), dark, PART_HEAD, name="eye")
        if q.brows:
            brow = [
                _on_face(side * 0.02, HEAD_C[1] - 0.006, 0.006),
                _on_face(side * 0.09, HEAD_C[1] + 0.016, 0.006),
                _on_face(side * 0.09, HEAD_C[1] + 0.034, 0.006),
                _on_face(side * 0.02, HEAD_C[1] + 0.012, 0.006),
            ]
            b.add(prims.fan(np.array(brow), front), dark, PART_HEAD, name="brow")


# (y, half width, half depth): a barrel, widest at the chest.
TORSO_RINGS = (
    (0.215, 0.128, 0.098),
    (0.25, 0.146, 0.114),
    (0.275, 0.15, 0.118),
    (0.305, 0.15, 0.118),
    (0.39, 0.152, 0.122),
    (0.447, 0.138, 0.108),
    (0.482, 0.08, 0.072),
)


def _torso_ring(y: float, grow: float, segs: int) -> np.ndarray:
    ys = [r[0] for r in TORSO_RINGS]
    rx = float(np.interp(y, ys, [r[1] for r in TORSO_RINGS]))
    rz = float(np.interp(y, ys, [r[2] for r in TORSO_RINGS]))
    return prims.ring(vec(0, y, 0), vec(0, 1, 0), rz + grow, rx + grow, segs, math.pi / segs)


def add_torso(b: MeshBuilder, q: Quality) -> None:
    uniform, trousers, strap = (linear_color(n) for n in ("uniform", "trousers", "strap"))
    body = prims.loft(
        [_torso_ring(y, 0.0, q.torso_segs) for y, _, _ in TORSO_RINGS], cap_start=True, cap_end=True
    )

    def pick(c: np.ndarray) -> tuple:
        if c[1] < 0.275:
            return trousers
        return strap if c[1] < 0.305 else uniform

    b.add(body, _face_colors(body, pick), PART_TORSO, _torso_weight, 60.0, "torso")
    if not q.fittings:
        return
    steps = ((0.27, 0.0), (0.29, 0.011), (0.31, 0.0))
    belt = prims.loft([_torso_ring(y, grow, q.torso_segs) for y, grow in steps])
    b.add(belt, strap, PART_TORSO, _torso_weight, 30.0, "belt")
    buckle = prims.box(vec(0, 0.29, -0.129), vec(0.046, 0.034, 0.012))
    b.add(buckle, linear_color("metal"), PART_TORSO, _torso_weight, name="buckle")
    for side in (-1.0, 1.0):
        # Flat bands lying on the chest: their other faces would never be seen.
        band = [
            vec(side * 0.075 + dx, y, -_chest_depth(side * 0.075 + dx, y) - 0.004)
            for dx, y in ((-0.017, 0.312), (0.017, 0.312), (0.017, 0.45), (-0.017, 0.45))
        ]
        b.add(
            prims.fan(np.array(band), vec(0, 0, -1)), linear_color("pack"), PART_TORSO,
            _torso_weight, name="shoulder_strap",
        )


def _chest_depth(x: float, y: float) -> float:
    ys = [r[0] for r in TORSO_RINGS]
    rx = float(np.interp(y, ys, [r[1] for r in TORSO_RINGS]))
    rz = float(np.interp(y, ys, [r[2] for r in TORSO_RINGS]))
    # The torso is an 8-sided loft, flatter than its ellipse: stay just outside the flats.
    return rz * math.sqrt(max(1.0 - (x / rx) ** 2, 0.0)) * 0.98 + 0.006


def add_backpack(b: MeshBuilder, q: Quality) -> None:
    pack, dark, light = (linear_color(n) for n in ("pack", "pack_dark", "pack_light"))
    strap, metal = linear_color("strap"), linear_color("metal")
    # Reaches above the shoulders, so more of it shows from the game camera.
    body = prims.box(vec(0, 0.385, 0.183), vec(0.26, 0.24, 0.13), 0.03 * q.bevel)
    colors = _face_colors(body, lambda c: dark if c[1] < 0.33 else pack)
    b.add(body, colors, PART_PACK, 1.0, 50.0, "pack")
    flap = prims.box(vec(0, 0.49, 0.187), vec(0.276, 0.075, 0.146), 0.022 * q.bevel)
    b.add(flap, light, PART_PACK, 1.0, 50.0, "pack_flap")
    for side in (-1.0, 1.0):
        band = prims.box(vec(side * 0.066, 0.405, 0.25), vec(0.034, 0.15, 0.012))
        b.add(band, strap, PART_PACK, 1.0, name="pack_strap")
        if q.fittings:
            corners = [(-0.022, -0.023), (0.022, -0.023), (0.022, 0.023), (-0.022, 0.023)]
            clasp = np.array([vec(side * 0.066 + dx, 0.4 + dy, 0.2575) for dx, dy in corners])
            b.add(prims.fan(clasp, vec(0, 0, 1)), metal, PART_PACK, 1.0, name="pack_buckle")


def add_legs(b: MeshBuilder, q: Quality) -> None:
    trousers, boot, sole = (linear_color(n) for n in ("trousers", "boot", "sole"))
    for side, part in ((-1.0, PART_LEG_L), (1.0, PART_LEG_R)):
        x = side * LEG_X
        # Widest at the knee: the puffed trouser leg of the concept.
        path = [vec(x, 0.085, 0), vec(x, KNEE_Y, 0), vec(x, 0.275, 0)]
        leg = prims.tube(path, [0.07, 0.078, 0.074], q.limb_segs)
        b.add(leg, trousers, part, _leg_weight, 80.0, "leg", weight2=_shin_weight)
        if q.bevel > 0.0:
            # A flat-bottomed upper with a round toe on a slightly wider sole.
            foot = _footprint(0.066, -0.142, 0.08, 0.028)
            top = _footprint(0.062, -0.066, 0.072, 0.03)
            layers = [(foot, 0.026), (foot, 0.062), (top * vec(1, 0, 1) + vec(0, 0, -0.03), 0.092), (top, 0.108)]
            pts = np.concatenate([ring + vec(x, y, 0) for ring, y in layers])
            b.add(prims.hull(pts), boot, part, _leg_weight, 50.0, "boot", weight2=1.0)
            tread = _footprint(0.072, -0.15, 0.086, 0.028)
            pts = np.concatenate([tread + vec(x, y, 0) for y in (0.0, 0.028)])
            b.add(prims.hull(pts), sole, part, _leg_weight, 50.0, "boot_sole", weight2=1.0)
        else:
            lo = [(sx * 0.07, 0.0, z) for sx in (-1, 1) for z in (-0.148, 0.084)]
            mid = [(sx * 0.07, 0.045, z) for sx in (-1, 1) for z in (-0.148, 0.084)]
            hi = [(sx * 0.06, 0.105, z) for sx in (-1, 1) for z in (-0.07, 0.074)]
            shoe = prims.hull(np.array(lo + mid + hi) + vec(x, 0, 0))
            b.add(shoe, boot, part, _leg_weight, 50.0, "boot", weight2=1.0)


def _footprint(half_x: float, toe_z: float, heel_z: float, corner: float) -> np.ndarray:
    """A rectangle with cut corners on y = 0, the toe towards -z."""
    pts = []
    for sx in (-1.0, 1.0):
        for z, sz in ((toe_z, 1.0), (heel_z, -1.0)):
            pts.append((sx * (half_x - corner), 0.0, z))
            pts.append((sx * half_x, 0.0, z + sz * corner))
    return np.array(pts)


def _ring_values(values: list[float], segs: int, caps: int) -> np.ndarray:
    """One value per tube ring, spread over the ring's vertices; cap centres take the end's."""
    out = np.repeat(np.array(values), segs)
    return np.concatenate([out, np.full(caps, values[-1] if caps == 1 else values[0])])


def add_arms(b: MeshBuilder, q: Quality) -> None:
    uniform, glove = linear_color("uniform"), linear_color("glove")
    grip = gun_to_world(vec(0.0, -0.012, 0.01)) + vec(0.012, 0.0, 0.0)
    fore = gun_to_world(vec(0.0, -0.012, -0.14)) + vec(-0.012, 0.0, 0.0)
    arms = (
        (1.0, vec(0.16, 0.335, 0.02), grip),
        (-1.0, vec(-0.158, 0.33, -0.1), fore),
    )
    for side, elbow, hand in arms:
        shoulder = vec(side * SHOULDER_X, SHOULDER_Y, 0.0)
        top = shoulder + vec(-side * 0.03, 0.03, 0.0)
        along = (hand - elbow) / np.linalg.norm(hand - elbow)
        wrist = hand - along * 0.045
        # Starts small inside the shoulder, so the upper arm ends in a round cap. The elbow ring
        # lies across the bend, so it is wider to keep the arm as thick there.
        arm = prims.tube([top, shoulder, elbow, wrist], [0.03, 0.055, 0.064, 0.046], q.limb_segs, True)
        weights = _ring_values([0.0, 0.0, 0.55, 1.0], q.limb_segs, 1)
        weights[-1] = 0.0
        b.add(arm, uniform, PART_ARMS, weights, 80.0, "arm")
        fist = prims.tube([wrist, hand + along * 0.045], [0.056, 0.05], q.limb_segs, True, True)
        b.add(fist, glove, PART_ARMS, 1.0, 60.0, "glove")


def gun_to_world(local: np.ndarray) -> np.ndarray:
    return np.asarray(local) @ prims.rot_x(GUN_PITCH).T + GUN_GRIP


def muzzle_position() -> np.ndarray:
    return gun_to_world(MUZZLE_LOCAL)


def add_gun(b: MeshBuilder, q: Quality) -> None:
    gun, light = linear_color("gun"), linear_color("gun_light")
    pitch = prims.rot_x(GUN_PITCH)

    def piece(center: tuple, size: tuple, color, tilt: float = 0.0, bevel: float = 0.0, name: str = ""):
        prim = prims.box(gun_to_world(vec(*center)), vec(*size), bevel, pitch @ prims.rot_x(tilt))
        b.add(prim, color, PART_ARMS, 1.0, 40.0, name)

    piece((0, 0.03, -0.02), (0.062, 0.078, 0.17), gun, 0.0, 0.012 * q.bevel, "gun_receiver")
    piece((0, 0.026, -0.14), (0.056, 0.062, 0.08), light, 0.0, 0.0, "gun_handguard")
    piece((0, 0.02, 0.085), (0.05, 0.066, 0.07), light, -0.12, 0.0, "gun_stock")
    piece((0, -0.05, -0.065), (0.038, 0.09, 0.056), gun, -0.22, 0.0, "gun_magazine")
    if q.gun_extras:
        piece((0, 0.074, -0.02), (0.018, 0.016, 0.05), light, 0.0, 0.0, "gun_sight")
    barrel = prims.tube(
        [gun_to_world(vec(0, 0.03, z)) for z in (-0.18, -0.225)], [0.019, 0.019], q.barrel_segs,
        cap_end=True,
    )
    b.add(barrel, gun, PART_ARMS, 1.0, 60.0, "gun_barrel")
    if q.gun_extras:
        muzzle = prims.tube(
            [gun_to_world(vec(0, 0.03, z)) for z in (-0.212, MUZZLE_LOCAL[2])],
            [0.028, 0.028],
            q.barrel_segs,
            cap_start=True,
            cap_end=True,
        )
        b.add(muzzle, light, PART_ARMS, 1.0, 60.0, "gun_muzzle")


def build_soldier(q: Quality, stripe: float = 1.0) -> dict:
    b = MeshBuilder()
    add_helmet(b, q, stripe)
    add_head(b, q)
    add_torso(b, q)
    add_backpack(b, q)
    add_legs(b, q)
    add_arms(b, q)
    add_gun(b, q)
    return b.build()
