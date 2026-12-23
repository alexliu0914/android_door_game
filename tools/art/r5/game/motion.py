"""Building blocks of the clips: a frame's controls, the body they give, the stride and delayed followers.

Angles are degrees, lengths metres, Blender axes: the soldier runs towards -Y, his left is +X.
"""

from __future__ import annotations

import functools
import math
from collections.abc import Callable
from dataclasses import dataclass, field

import numpy as np
from mathutils import Vector

from bust import spec
from bust.rig import two_bone
from parts5 import poses

from . import skeleton as sk
from .skeleton import about, at, euler, mix, move, turn


MOST_BEND = 42.0  # degrees at the wrist of a hand that is off the gun


@dataclass
class Frame:
    """What an animator would set on the controllers. Turns are (face yaw, lean forward, lean to the left) in the world."""

    offset: tuple = (0.0, 0.0, 0.0)  # of the hips
    hips: np.ndarray = field(default_factory=lambda: np.eye(4))
    chest: np.ndarray = field(default_factory=lambda: np.eye(4))
    head: np.ndarray = field(default_factory=lambda: np.eye(4))
    feet: dict = field(default_factory=dict)  # side -> foot matrix
    gun: np.ndarray | None = None  # in the world; None: the right hand is free and carries it along
    shrug: dict = field(default_factory=lambda: {1: (0.0, 0.0, 0.0), -1: (0.0, 0.0, 0.0)})
    elbow: dict = field(default_factory=dict)  # side -> pole direction in the chest
    hands: dict = field(default_factory=dict)  # side -> hand matrix in the chest, for a hand that is off the gun
    fist: bool = False
    stretch: tuple = (0.0, 0.0)  # the chest above the hips and the head above the chest: the toy's own spring
    pack: np.ndarray = field(default_factory=lambda: np.eye(4))
    cape: np.ndarray = field(default_factory=lambda: np.eye(4))


def foot(x: float, y: float, clear: float = 0.0, pitch: float = 0.0, yaw: float = 0.0, side: int = 1) -> np.ndarray:
    """A boot whose lowest point is clear above the ground; x is measured outwards."""
    px, py, pz, _, _ = poses.foot(x, y, clear, pitch)
    return move((px * side, py, pz)) @ turn("Z", yaw * side) @ turn("X", pitch)


def _joined(parent: np.ndarray, pivot, rotation: np.ndarray) -> np.ndarray:
    """A trunk part with its own rotation in the world, hinged to its parent at pivot."""
    return move(at(parent, pivot)) @ rotation @ move(-np.asarray(pivot, float))


def trunk(f: Frame) -> tuple:
    """hips, spine, chest, neck, head as matrices that move rest points."""
    pivot = np.array(spec.HIP_PIVOT)
    hips = move(pivot + f.offset) @ f.hips @ move(-pivot)
    spine = _joined(hips, (0.0, 0.0, sk.SPINE_Z), mix(f.hips, f.chest, 0.5))
    chest = move((0.0, 0.0, f.stretch[0])) @ _joined(spine, (0.0, 0.0, sk.CHEST_Z), f.chest)
    neck = _joined(chest, (0.0, 0.0, sk.NECK_Z), mix(f.chest, f.head, 0.3))
    head = _joined(neck, np.array(spec.NECK_PIVOT) + (0.0, 0.0, spec.HEAD_LIFT), f.head)
    return hips, spine, chest, neck, move((0.0, 0.0, f.stretch[1])) @ head


def _limb(root, target, upper: float, lower: float, pole) -> tuple:
    mid, end = two_bone(Vector(root), Vector(target), upper, lower, Vector(pole))
    return np.array(mid), np.array(end), float(np.linalg.norm(np.asarray(target) - np.array(end)))


def _eased(hand: np.ndarray, fore: np.ndarray) -> np.ndarray:
    """A free hand never bends further than a wrist can."""
    bend = math.degrees(Vector(hand[:3, 0]).angle(Vector(fore)))
    if bend <= MOST_BEND:
        return hand
    straight = sk.arc(hand[:3, 0], fore) @ move(-hand[:3, 3]) @ hand
    return move(hand[:3, 3]) @ mix(hand, straight, 1.0 - MOST_BEND / bend)


def body(f: Frame) -> tuple[sk.Body, dict]:
    """The posed body, and for the checks how far each limb fell short of its target."""
    base, miss = sk.rest(), {}
    hips, spine, chest, neck, head = trunk(f)
    arms, legs = {}, {}
    for side in (-1, 1):
        shoulder = at(chest, base.arms[side][0] + np.asarray(f.shrug[side], float))
        if side in f.hands:
            hand = chest @ f.hands[side]
        else:
            hand = f.gun @ np.linalg.inv(base.into[side])
        elbow, wrist, miss[f"arm{side}"] = _limb(shoulder, hand[:3, 3], spec.UPPER_ARM, spec.FOREARM,
                                                 chest[:3, :3] @ np.asarray(f.elbow[side], float))
        if side in f.hands:
            hand = _eased(hand, wrist - elbow)
        arms[side] = (shoulder, elbow, wrist, move(wrist - hand[:3, 3]) @ hand)
        hip, ankle = at(hips, base.legs[side][0]), f.feet[side][:3, 3]
        knee, end, miss[f"leg{side}"] = _limb(hip, ankle, spec.THIGH, spec.SHIN, f.hips[:3, :3] @ np.array([side * 0.12, -1.0, 0.1]))
        legs[side] = (hip, knee, end, move(end - ankle) @ f.feet[side])
    return sk.Body(hips, spine, chest, neck, head, arms, legs, f.pack, f.cape, f.fist), miss


# --- the stride ----------------------------------------------------------------------------------
CONTACT = 0.30  # share of the cycle a foot is on the ground: less than half, so between two steps he flies
FLAT = 0.14  # until here the whole sole stands, then it rolls over the toe
SPEED = 1.10  # metres the ground runs back in one cycle
LAND = -0.088  # where the ankle lands, ahead of the hips
PUSH = 38.0  # pitch of the boot as the toe leaves the ground
# The free leg: phase, ankle y, clearance of the lowest point, pitch. The heel kicks up behind and shows its sole, the boot
# swings past on the outside, then the knee comes up in front. It cannot pass much higher: hip and ankle are only 0.155 m
# apart, and a leg folded to less than 0.06 m would flip its knee from back to front within one frame.
SWING = ((0.38, 0.126, 0.018, 64.0), (0.47, 0.122, 0.046, 90.0), (0.56, 0.105, 0.064, 98.0), (0.65, 0.066, 0.056, 82.0),
         (0.735, 0.004, 0.036, 46.0), (0.82, -0.066, 0.070, 15.0), (0.91, -0.096, 0.046, -6.0))


def ease(x: float) -> float:
    x = min(max(x, 0.0), 1.0)
    return x * x * (3.0 - 2.0 * x)


def _roll(u: float) -> float:
    return PUSH * max((u - FLAT) / (CONTACT - FLAT), 0.0) ** 1.6


@functools.lru_cache(maxsize=1)
def _footfall() -> tuple[np.ndarray, np.ndarray]:
    """Phase and ankle y of a planted foot. The boot is stiff, so it rolls over its rounded front edge: whichever point of
    the sole touches the ground at a moment has the ground's own speed, and the ankle follows from that."""
    sole = np.array(poses.SOLE)
    phases = np.linspace(0.0, CONTACT, 400)
    place, out = LAND, [LAND]
    for a, b in zip(phases, phases[1:]):
        (c0, s0), (c1, s1) = ((math.cos(math.radians(_roll(u))), math.sin(math.radians(_roll(u)))) for u in (a, b))
        k = int(np.argmin(sole[:, 1] * (c0 + c1) + sole[:, 0] * (s0 + s1)))
        y, z = sole[k]
        place += SPEED * (b - a) + (y * c0 - z * s0) - (y * c1 - z * s1)
        out.append(place)
    return phases, np.array(out)


def planted(u: float) -> tuple[float, float, float]:
    """Ankle y, clearance and pitch while the foot is on the running ground."""
    if u <= FLAT:
        return LAND + SPEED * u, 0.0, 0.0
    return float(np.interp(u, *_footfall())), 0.0, _roll(u)


def stride(u: float, high: float = 1.0) -> tuple[float, float, float]:
    """Ankle y, clearance and pitch of one leg at phase u; it lands at 0. The swing leaves and meets the ground's own speed.
    high: a share of the full knee lift."""
    u %= 1.0
    if u <= CONTACT:
        return planted(u)
    h = 1e-3
    rows = [(CONTACT, *planted(CONTACT)), *SWING, (1.0, *planted(0.0))]
    keys, values = np.array([r[0] for r in rows]), np.array([r[1:] for r in rows])
    values[4:7, 1] *= high
    slopes = np.gradient(values, keys, axis=0)
    slopes[0] = (np.array(planted(CONTACT)) - planted(CONTACT - h)) / h
    slopes[-1] = (np.array(planted(h)) - planted(0.0)) / h
    slopes[-1][2] = 40.0
    slopes[0][1], slopes[-1][1] = 0.10, -0.12
    k = min(int(np.searchsorted(keys, u, side="right")) - 1, len(keys) - 2)
    w = keys[k + 1] - keys[k]
    t = (u - keys[k]) / w
    out = ((1 + 2 * t) * (1 - t) ** 2 * values[k] + t * (1 - t) ** 2 * w * slopes[k] + t * t * (3 - 2 * t) * values[k + 1]
           + t * t * (t - 1) * w * slopes[k + 1])
    return float(out[0]), max(float(out[1]), 0.0), float(out[2])


# --- delayed followers ---------------------------------------------------------------------------
@dataclass
class Spring:
    """Something soft that hangs on the chest: it is late when the chest moves and swings on for a moment."""

    pivot: tuple
    rate: float  # swings per second
    damping: float  # 1 never swings past
    lift: float  # degrees per m/s2 that the chest falls away under it
    sway: float  # degrees per m/s2 sideways
    drag: float  # degrees per degree/s the chest pitches
    low: float  # limits of the outward swing, degrees
    high: float


PACK = Spring(sk.PACK_PIVOT, 3.4, 0.38, 0.32, 0.10, 0.010, -0.6, 7.0)
CAPE = Spring(sk.CAPE_PIVOT, 2.6, 0.42, 0.85, 0.35, 0.030, -2.0, 34.0)


def follow(spring: Spring, chests: list, rest_lift: list, loop: bool) -> list:
    """One local matrix per frame. chests: the chest's matrices; rest_lift: the outward angle it would settle at."""
    n = len(chests) - 1
    spot = np.array([at(m, spring.pivot) for m in chests])
    pitch = np.degrees([math.atan2(m[2, 1], m[2, 2]) for m in chests])
    steps, dt = 12, 1.0 / (sk.FPS * 12)
    t = np.arange(n * steps + 1) / steps
    curve = _spline(np.arange(n + 1), np.column_stack([spot, pitch, rest_lift]), loop)(t)
    speed = np.gradient(curve, dt, axis=0, edge_order=1)
    push = np.gradient(speed, dt, axis=0, edge_order=1)
    if loop:
        speed, push = (_wrapped(curve, dt, k) for k in (1, 2))
    w = 2.0 * math.pi * spring.rate
    state, out = np.array([curve[0, 4], 0.0]), []
    velocity = np.zeros(2)
    for lap in range(8 if loop else 1):
        for i in range(n * steps + 1):
            if lap == (7 if loop else 0) and i % steps == 0:
                out.append(state.copy())
            goal = np.array([curve[i, 4] - spring.drag * speed[i, 3] - spring.lift * push[i, 2], spring.sway * push[i, 0]])
            if i < n * steps:
                velocity += (w * w * (goal - state) - 2.0 * spring.damping * w * velocity) * dt
                state = state + velocity * dt
    angle = [spring.low + (spring.high - spring.low) * _squash((a - spring.low) / (spring.high - spring.low)) for a, _ in out]
    if loop:
        angle[-1], out[-1] = angle[0], out[0]
    return [about(spring.pivot, turn("Y", s) @ turn("X", a)) for a, (_, s) in zip(angle, out)]


def _squash(x: float) -> float:
    """Keeps 0..1 with soft ends."""
    return 0.5 * (math.sqrt(x * x + 0.004) - math.sqrt((x - 1.0) ** 2 + 0.004) + 1.0)


def _wrapped(curve: np.ndarray, dt: float, order: int) -> np.ndarray:
    ring = curve[:-1]
    ahead, behind = np.roll(ring, -1, 0), np.roll(ring, 1, 0)
    out = (ahead - behind) / (2 * dt) if order == 1 else (ahead - 2 * ring + behind) / dt**2
    return np.vstack([out, out[:1]])


def _spline(x: np.ndarray, y: np.ndarray, loop: bool) -> Callable:
    from scipy.interpolate import CubicSpline

    if loop:
        y = y.copy()
        y[-1] = y[0]
    return CubicSpline(x, y, bc_type="periodic" if loop else "clamped")


__all__ = ["CAPE", "CONTACT", "Frame", "PACK", "SPEED", "body", "ease", "euler", "follow", "foot", "stride", "trunk"]
