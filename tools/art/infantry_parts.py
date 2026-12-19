"""The parametric infantry soldier (P4-A6.0). One function per body part; QUALITIES holds the
three levels of detail. All three share every dimension below, so they differ only in how round
the shapes are and which small fittings exist.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

import infantry_prims as prims
from infantry_materials import (
    HIP_Y,
    PART_ARMS,
    PART_HEAD,
    PART_LEG_L,
    PART_LEG_R,
    PART_TORSO,
    SHOULDER_Y,
    WAIST_Y,
    linear_color,
)
from infantry_prims import MeshBuilder, vec

HEAD_C = vec(0.0, 0.64, 0.0)
HEAD_R = 0.13
DOME_C = vec(0.0, 0.69, 0.0)
DOME_R = vec(0.18, 0.215, 0.205)
STRIPE_HALF = 0.04
# The brim sits a little under the dome's centre in front and lower still at the back.
DOME_FRONT_DEG = -4.0
DOME_BACK_DEG = 196.0
EAR_Y = 0.665
EAR_R = 0.07
EAR_OUT = 0.205  # half the model's full width: 0.41 m, inside the 0.42 m formation spacing
LEG_X = 0.07
# The rifle is built pointing forward (-z) around its grip, then pitched up about it.
GUN_GRIP = vec(0.09, 0.395, -0.08)
GUN_PITCH = math.radians(10.0)
MUZZLE_LOCAL = vec(0.0, 0.025, -0.33)


@dataclass(frozen=True)
class Quality:
    name: str
    dome_fracs: tuple[float, ...]  # x of each dome ring as a share of the helmet's half width
    dome_arcs: int
    brim_thick: bool
    ear_segs: int
    ear_inner: bool
    head_segs: int
    head_lats: tuple[float, ...]
    eye_sides: int
    brows: bool
    torso_segs: int
    belt: bool
    straps: bool
    epaulettes: bool
    pack_bevel: float
    pack_fittings: int  # 0 none, 1 straps, 2 straps and buckles
    limb_segs: int
    elbows: bool
    glove_bevel: float
    glove_round: bool
    boot_bevel: float
    gun_bevel: float
    barrel_segs: int
    gun_extras: bool


_S = STRIPE_HALF / DOME_R[0]
QUALITIES = {
    "lite": Quality(
        name="lite",
        dome_fracs=(-1.0, -0.72, -_S, _S, 0.72, 1.0),
        dome_arcs=6,
        brim_thick=False,
        ear_segs=6,
        ear_inner=False,
        head_segs=6,
        head_lats=(-55.0, -8.0, 38.0),
        eye_sides=4,
        brows=False,
        torso_segs=6,
        belt=False,
        straps=False,
        epaulettes=False,
        pack_bevel=0.0,
        pack_fittings=0,
        limb_segs=4,
        elbows=True,
        glove_bevel=0.0,
        glove_round=False,
        boot_bevel=0.0,
        gun_bevel=0.0,
        barrel_segs=4,
        gun_extras=False,
    ),
    "standard": Quality(
        name="standard",
        dome_fracs=(-1.0, -0.9, -0.62, -_S, _S, 0.62, 0.9, 1.0),
        dome_arcs=9,
        brim_thick=False,
        ear_segs=8,
        ear_inner=True,
        head_segs=8,
        head_lats=(-62.0, -28.0, 5.0, 38.0),
        eye_sides=6,
        brows=True,
        torso_segs=8,
        belt=True,
        straps=True,
        epaulettes=True,
        pack_bevel=0.026,
        pack_fittings=2,
        limb_segs=6,
        elbows=True,
        glove_bevel=0.0,
        glove_round=True,
        boot_bevel=0.032,
        gun_bevel=0.0,
        barrel_segs=6,
        gun_extras=True,
    ),
    "high": Quality(
        name="high",
        dome_fracs=(-1.0, -0.95, -0.8, -0.55, -_S, 0.0, _S, 0.55, 0.8, 0.95, 1.0),
        dome_arcs=16,
        brim_thick=True,
        ear_segs=12,
        ear_inner=True,
        head_segs=12,
        head_lats=(-70.0, -45.0, -20.0, 5.0, 25.0, 42.0),
        eye_sides=8,
        brows=True,
        torso_segs=12,
        belt=True,
        straps=True,
        epaulettes=True,
        pack_bevel=0.028,
        pack_fittings=2,
        limb_segs=10,
        elbows=True,
        glove_bevel=0.024,
        glove_round=False,
        boot_bevel=0.034,
        gun_bevel=0.008,
        barrel_segs=8,
        gun_extras=True,
    ),
}


def _leg_weight(pos: np.ndarray) -> np.ndarray:
    return (HIP_Y - pos[:, 1]) / HIP_Y


def _torso_weight(pos: np.ndarray) -> np.ndarray:
    return (pos[:, 1] - WAIST_Y) / (SHOULDER_Y - WAIST_Y)


def _face_colors(prim, pick) -> np.ndarray:
    pos, tris = prim
    centers = pos[tris].mean(axis=1)
    return np.array([pick(c) for c in centers])


def _dome_ring(frac: float, arcs: int) -> np.ndarray:
    scale = math.sqrt(max(1.0 - frac * frac, 0.0))
    # The crown (90 degrees) is always sampled, so every quality is the same height.
    half = arcs // 2
    front = np.linspace(DOME_FRONT_DEG, 90.0, half + 1)
    back = np.linspace(90.0, DOME_BACK_DEG, arcs - half + 1)
    t = np.radians(np.concatenate([front, back[1:]]))
    x = np.full_like(t, DOME_C[0] + frac * DOME_R[0])
    y = DOME_C[1] + DOME_R[1] * scale * np.sin(t)
    z = DOME_C[2] - DOME_R[2] * scale * np.cos(t)
    return np.stack([x, y, z], axis=1)


def add_helmet(b: MeshBuilder, q: Quality) -> None:
    blue, light, white = (linear_color(n) for n in ("helmet", "helmet_light", "stripe"))
    rings = [_dome_ring(f, q.dome_arcs) for f in q.dome_fracs]
    dome = prims.loft(rings, closed=False)
    stripe_x = STRIPE_HALF - 1e-4
    colors = _face_colors(dome, lambda c: white if abs(c[0]) < stripe_x else blue)
    b.add(dome, colors, PART_HEAD, smooth=180.0, name="helmet_dome")

    # The brim follows the dome's open edge: the front ends left to right, then the back ends.
    inner = rings[1:-1]
    edge = np.array([r[0] for r in inner] + [r[-1] for r in reversed(inner)])
    out = edge - DOME_C
    out[:, 1] = 0.0
    out /= np.linalg.norm(out, axis=1, keepdims=True)
    down = vec(0.0, -1.0, 0.0)
    if q.brim_thick:
        loops = [
            edge,
            edge + out * 0.026 + down * 0.006,
            edge + out * 0.026 + down * 0.022,
            edge - out * 0.03 + down * 0.02,
        ]
    else:
        loops = [edge, edge + out * 0.026 + down * 0.014, edge - out * 0.03 + down * 0.016]
    b.add(prims.loft(loops, closed=True), light, PART_HEAD, smooth=50.0, name="helmet_brim")

    for side in (-1.0, 1.0):
        axis = vec(side, 0.0, 0.0)
        base = vec(side * 0.15, EAR_Y, 0.01)
        tip = vec(side * (EAR_OUT - (0.012 if q.ear_inner else 0.0)), EAR_Y, 0.01)
        cup = [prims.ring(p, axis, EAR_R, EAR_R, q.ear_segs) for p in (base, tip)]
        b.add(prims.loft(cup, cap_end=True), blue, PART_HEAD, smooth=40.0, name="ear_cup")
        if q.ear_inner:
            cap = vec(side * EAR_OUT, EAR_Y, 0.01)
            disc = [prims.ring(p, axis, EAR_R * 0.6, EAR_R * 0.6, q.ear_segs) for p in (tip, cap)]
            b.add(prims.loft(disc, cap_end=True), light, PART_HEAD, smooth=40.0, name="ear_disc")


def _on_face(x: float, y: float, lift: float) -> np.ndarray:
    """The point of the head's front surface at (x, y), pushed out by lift."""
    dx, dy = x - HEAD_C[0], y - HEAD_C[1]
    z = math.sqrt(max(HEAD_R * HEAD_R - dx * dx - dy * dy, 0.0))
    return vec(x, y, HEAD_C[2] - z - lift)


def add_head(b: MeshBuilder, q: Quality) -> None:
    skin, dark = linear_color("skin"), linear_color("eye")
    up = vec(0.0, 1.0, 0.0)
    rings = []
    for lat in q.head_lats:
        a = math.radians(lat)
        center = HEAD_C + up * HEAD_R * math.sin(a)
        r = HEAD_R * math.cos(a)
        rings.append(prims.ring(center, up, r, r, q.head_segs, math.pi / q.head_segs))
    head = prims.loft(rings, cap_start=True)
    # Hair: the back of the head shows dark under the helmet, as in the turnaround.
    colors = _face_colors(head, lambda c: dark if c[2] > 0.035 else skin)
    b.add(head, colors, PART_HEAD, smooth=180.0, name="head")

    front = vec(0.0, 0.0, -1.0)
    for side in (-1.0, 1.0):
        # Flat on top and bottom, so a low-sided eye reads as an oval and not a diamond.
        turn = math.pi / q.eye_sides if q.eye_sides % 4 == 0 else 0.0
        t = np.arange(q.eye_sides) * (math.tau / q.eye_sides) + turn
        eye_y = HEAD_C[1] - 0.04
        eye = [
            _on_face(side * 0.052 + 0.023 * math.cos(a), eye_y + 0.035 * math.sin(a), 0.004)
            for a in t
        ]
        b.add(prims.fan(np.array(eye), front), dark, PART_HEAD, name="eye")
        if q.brows:
            # Lower towards the nose: the stern look of the concept.
            brow = [
                _on_face(side * 0.02, HEAD_C[1] - 0.008, 0.006),
                _on_face(side * 0.085, HEAD_C[1] + 0.012, 0.006),
                _on_face(side * 0.085, HEAD_C[1] + 0.027, 0.006),
                _on_face(side * 0.02, HEAD_C[1] + 0.007, 0.006),
            ]
            b.add(prims.fan(np.array(brow), front), dark, PART_HEAD, name="brow")


TORSO_RINGS = (
    (0.25, 0.134, 0.095),
    (0.305, 0.132, 0.1),
    (0.335, 0.13, 0.1),
    (0.43, 0.13, 0.105),
    (0.495, 0.115, 0.092),
    (0.525, 0.07, 0.06),
)


def _torso_radii(y: float) -> tuple[float, float]:
    ys = [r[0] for r in TORSO_RINGS]
    return (
        float(np.interp(y, ys, [r[1] for r in TORSO_RINGS])),
        float(np.interp(y, ys, [r[2] for r in TORSO_RINGS])),
    )


def _torso_ring(y: float, grow: float, segs: int) -> np.ndarray:
    rx, rz = _torso_radii(y)
    # frame(+y) puts u on z and v on x, so the first radius is the depth.
    return prims.ring(vec(0, y, 0), vec(0, 1, 0), rz + grow, rx + grow, segs, math.pi / segs)


def add_torso(b: MeshBuilder, q: Quality) -> None:
    uniform, trousers, strap = (linear_color(n) for n in ("uniform", "trousers", "strap"))
    rings = [_torso_ring(y, 0.0, q.torso_segs) for y, _, _ in TORSO_RINGS]
    body = prims.loft(rings, cap_start=True, cap_end=True)

    def pick(c: np.ndarray) -> tuple:
        if c[1] < 0.305:
            return trousers
        if c[1] < 0.335:
            return strap
        return uniform

    b.add(body, _face_colors(body, pick), PART_TORSO, _torso_weight, 60.0, "torso")
    if q.belt:
        steps = ((0.299, 0.0), (0.305, 0.008), (0.335, 0.008), (0.341, 0.0))
        belt = prims.loft([_torso_ring(y, grow, q.torso_segs) for y, grow in steps])
        b.add(belt, strap, PART_TORSO, _torso_weight, 30.0, "belt")
        buckle = prims.box(vec(0, 0.32, -0.111), vec(0.042, 0.032, 0.012))
        b.add(buckle, linear_color("metal"), PART_TORSO, _torso_weight, name="buckle")
    if q.straps:
        for side in (-1.0, 1.0):
            front = prims.box(
                vec(side * 0.065, 0.415, -0.094), vec(0.03, 0.165, 0.014), rot=prims.rot_x(-0.07)
            )
            b.add(front, linear_color("pack"), PART_TORSO, _torso_weight, name="shoulder_strap")
    if q.epaulettes:
        for side in (-1.0, 1.0):
            pad = prims.box(
                vec(side * 0.105, 0.507, 0.0), vec(0.055, 0.012, 0.075), rot=prims.rot_z(-side * 0.5)
            )
            b.add(pad, linear_color("gold"), PART_TORSO, _torso_weight, name="epaulette")


def add_backpack(b: MeshBuilder, q: Quality) -> None:
    pack, strap, metal = (linear_color(n) for n in ("pack", "strap", "metal"))
    body = prims.box(vec(0, 0.39, 0.155), vec(0.23, 0.2, 0.11), q.pack_bevel)
    b.add(body, pack, PART_TORSO, _torso_weight, 50.0, "pack")
    flap = prims.box(vec(0, 0.467, 0.158), vec(0.246, 0.08, 0.126), q.pack_bevel * 0.7)
    b.add(flap, pack, PART_TORSO, _torso_weight, 50.0, "pack_flap")
    if q.pack_fittings == 0:
        return
    for side in (-1.0, 1.0):
        band = prims.box(vec(side * 0.058, 0.42, 0.214), vec(0.03, 0.14, 0.012))
        b.add(band, strap, PART_TORSO, _torso_weight, name="pack_strap")
        if q.pack_fittings > 1:
            clasp = prims.box(vec(side * 0.058, 0.415, 0.222), vec(0.038, 0.042, 0.01))
            b.add(clasp, metal, PART_TORSO, _torso_weight, name="pack_buckle")


def add_legs(b: MeshBuilder, q: Quality) -> None:
    trousers, boot = linear_color("trousers"), linear_color("boot")
    for side, part in ((-1.0, PART_LEG_L), (1.0, PART_LEG_R)):
        x = side * LEG_X
        leg = prims.tube([vec(x, 0.09, 0), vec(x, 0.3, 0)], [0.06, 0.066], q.limb_segs)
        b.add(leg, trousers, part, _leg_weight, 80.0, "leg")
        if q.boot_bevel > 0.0:
            shoe = prims.box(vec(x, 0.057, -0.03), vec(0.118, 0.114, 0.21), q.boot_bevel)
        else:
            # A box whose top is pulled back from the toe.
            lo = [(sx * 0.059, 0.0, z) for sx in (-1, 1) for z in (-0.135, 0.075)]
            hi = [(sx * 0.052, 0.114, z) for sx in (-1, 1) for z in (-0.075, 0.068)]
            shoe = prims.hull(np.array(lo + hi) + vec(x, 0, 0))
        b.add(shoe, boot, part, _leg_weight, 50.0, "boot")


def add_arms(b: MeshBuilder, q: Quality) -> None:
    uniform, glove = linear_color("uniform"), linear_color("glove")
    lift = math.sin(GUN_PITCH) * 0.14
    arms = (
        # Right hand on the grip, left hand under the handguard.
        (vec(0.148, SHOULDER_Y, 0.0), vec(0.162, 0.385, 0.045), vec(0.105, 0.37, -0.095)),
        (vec(-0.148, SHOULDER_Y, 0.0), vec(-0.16, 0.385, -0.06), vec(0.055, 0.382 + lift, -0.215)),
    )
    for shoulder, elbow, hand in arms:
        if q.elbows:
            path, radii = [shoulder, elbow, hand], [0.045, 0.042, 0.038]
        else:
            path, radii = [shoulder, hand], [0.045, 0.038]
        arm = prims.tube(path, radii, q.limb_segs, cap_start=True)
        b.add(arm, uniform, PART_ARMS, 0.0, 80.0, "arm")
        if q.glove_round:
            along = (hand - elbow) / np.linalg.norm(hand - elbow)
            ends = [hand - along * 0.035, hand + along * 0.04]
            fist = prims.tube(ends, [0.048, 0.043], q.limb_segs, cap_start=True, cap_end=True)
        else:
            fist = prims.box(hand, vec(0.088, 0.082, 0.088), q.glove_bevel)
        b.add(fist, glove, PART_ARMS, 0.0, 50.0, "glove")


def gun_to_world(local: np.ndarray) -> np.ndarray:
    return np.asarray(local) @ prims.rot_x(GUN_PITCH).T + GUN_GRIP


def muzzle_position() -> np.ndarray:
    return gun_to_world(MUZZLE_LOCAL)


def add_gun(b: MeshBuilder, q: Quality) -> None:
    gun = linear_color("gun")
    pitch = prims.rot_x(GUN_PITCH)

    def piece(center: tuple, size: tuple, tilt: float = 0.0, bevel: float = 0.0, name: str = ""):
        rot = pitch @ prims.rot_x(tilt)
        prim = prims.box(gun_to_world(vec(*center)), vec(*size), bevel, rot)
        b.add(prim, gun, PART_ARMS, 0.0, 40.0, name)

    piece((0, 0.02, -0.04), (0.05, 0.065, 0.2), 0.0, q.gun_bevel, "gun_receiver")
    piece((0, 0.015, -0.19), (0.044, 0.05, 0.1), 0.0, q.gun_bevel, "gun_handguard")
    piece((0, -0.05, -0.075), (0.028, 0.085, 0.042), -0.25, 0.0, "gun_magazine")
    if q.gun_extras:
        piece((0, -0.035, 0.0), (0.03, 0.06, 0.035), 0.2, 0.0, "gun_grip")
        piece((0, 0.062, -0.03), (0.014, 0.02, 0.035), 0.0, 0.0, "gun_sight")
    barrel = prims.tube(
        [gun_to_world(vec(0, 0.025, z)) for z in (-0.24, -0.31)], [0.014, 0.014], q.barrel_segs,
        cap_end=True,
    )
    b.add(barrel, gun, PART_ARMS, 0.0, 60.0, "gun_barrel")
    if q.gun_extras:
        muzzle = prims.tube(
            [gun_to_world(vec(0, 0.025, z)) for z in (-0.3, MUZZLE_LOCAL[2])],
            [0.021, 0.021],
            q.barrel_segs,
            cap_start=True,
            cap_end=True,
        )
        b.add(muzzle, gun, PART_ARMS, 0.0, 60.0, "gun_muzzle")


def build_soldier(q: Quality) -> dict:
    b = MeshBuilder()
    add_helmet(b, q)
    add_head(b, q)
    add_torso(b, q)
    add_backpack(b, q)
    add_legs(b, q)
    add_arms(b, q)
    add_gun(b, q)
    return b.build()
