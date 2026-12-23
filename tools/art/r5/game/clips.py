"""The ten clips of the R5 soldier (30 frames a second). Names and lengths are the contract's.

A clip is a list of Frames, one per key: a loop of n frames has keys 0..n and key n equals key 0; a clip that plays
once has keys 0..n too. Aim/AimKick and RunAim/RunAimKick are the runtime layers: the same frames with
no recoil and with all of it, so a soldier's own shots never touch the run's rhythm.
"""

from __future__ import annotations

import functools
import math
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np
from mathutils import Vector

from bust.rig import solve
from parts5 import poses

from . import motion as mo
from . import skeleton as sk
from .motion import Frame, euler
from .skeleton import at, mix, move, turn

TAU = math.tau
SHOT = 10  # frames between two shots: three a second
# Recoil by frame after a shot: all of it within one frame, back in five, then a hair too far forward.
KICK = (0.0, 1.0, 0.80, 0.52, 0.28, 0.11, 0.0, -0.05, -0.04, -0.015)
RUN = 15
FAR = 0.1555  # shoulder to wrist; the arm's bones are 0.158 long together
# Aiming, the barrel points exactly down the lane (the still pose looks 6 degrees aside) and both hands stay on the gun
# while it kicks, which the short left arm only reaches if the chest turns a little further than in the still pose.
# Chest yaw, then the grip's shift from where the still pose holds it, found by a search for clearance and reach.
AIM_YAW, AIM_SHIFT = -43.0, (0.0135, -0.0140, 0.0215)
RUN_HIPS = -23.0
RUN_YAW, RUN_SHIFT = -46.0, (0.0160, -0.0150, 0.0110)


@dataclass(frozen=True)
class Clip:
    frames: int
    loop: bool
    make: Callable  # frame -> Frame, frame may be a fraction
    lift: float = 0.0  # how far the running wind holds the cape's back out, degrees
    speed: float = 0.0  # ground speed the feet are made for, metres per second


def recoil(frame: float) -> float:
    k = frame % SHOT
    i = int(k)
    return KICK[i] + (KICK[(i + 1) % SHOT] - KICK[i]) * (k - i)


# --- the approved poses as frames ------------------------------------------------------------------
@functools.lru_cache(maxsize=None)
def base(name: str) -> dict:
    """The chest's turn, the gun in the chest and the shoulders and elbows of an approved pose."""
    pose = poses.POSES[name]
    rig = solve(pose)
    torso = np.array(rig.torso)
    gun = np.array(rig.gun)
    return {"turn": move(-torso[:3, 3]) @ torso, "torso": torso, "gun": gun, "pose": pose,
            "held": np.linalg.inv(torso) @ gun, "shrug": {1: pose.shrug_l, -1: pose.shrug_r},
            "elbow": {1: pose.elbow_l, -1: pose.elbow_r}}


def plus(a, b) -> tuple:
    return tuple(float(x + y) for x, y in zip(a, b))


def kicked(f: Frame, r: float, late: float | None = None) -> Frame:
    """Adds a shot's recoil: the gun jumps back and its muzzle up, the right shoulder gives, the chest rocks a little
    later. Head, hips and feet stay, so 300 firing soldiers do not tremble."""
    late = r if late is None else late
    grip = f.gun[:3, 3]
    f.gun = move(grip + np.array([0.0, 0.014, 0.003]) * r) @ turn("X", -4.6 * r) @ move(-grip) @ f.gun
    f.chest = turn("X", -2.2 * late) @ turn("Z", -1.4 * late) @ f.chest
    f.shrug = {1: plus(f.shrug[1], (0.0, 0.004 * r, 0.001 * r)), -1: plus(f.shrug[-1], (0.0, 0.010 * r, 0.002 * r))}
    return within_reach(f)


def within_reach(f: Frame) -> Frame:
    """Draws the gun towards him, softly, before the left arm is stretched out: a dead straight arm shows as a jerk at the
    elbow, and would let go of the gun a moment later."""
    shoulder = at(mo.trunk(f)[2], sk.rest().arms[1][0] + np.asarray(f.shrug[1]))
    way = (f.gun @ np.linalg.inv(sk.rest().into[1]))[:3, 3] - shoulder
    length = float(np.linalg.norm(way))
    over = length - FAR
    f.gun = move(-way / length * 0.5 * (over + math.sqrt(over * over + 0.0015**2))) @ f.gun
    return f


# --- standing ------------------------------------------------------------------------------------
def aim(frame: float, r: float = 0.0, late: float | None = None) -> Frame:
    """Braced behind the gun; only his breath moves, and the gun with it by less than a millimetre and a half."""
    b = base("shoot")
    p = TAU * frame / 48.0
    breath = 0.5 - 0.5 * math.cos(p)
    f = Frame(offset=plus(b["pose"].hips, (0.0, 0.0, -0.0015 * (1.0 - breath))), hips=euler(-27.0, 4.0, -2.5),
              chest=euler(AIM_YAW, 5.0 - 0.7 * breath, -4.2), head=euler(-3.0, 1.5 + 0.5 * math.sin(p), -1.0),
              feet=_stand(b["pose"]), shrug={s: plus(v, (0.0, 0.0, 0.0015 * breath)) for s, v in b["shrug"].items()}, elbow=b["elbow"])
    f.gun = move((0.0, 0.0, 0.0014 * breath)) @ aim_gun()
    return kicked(f, r, late)


@functools.lru_cache(maxsize=1)
def aim_gun() -> np.ndarray:
    b = base("shoot")
    f = Frame(offset=b["pose"].hips, hips=euler(-27.0, 4.0, -2.5), chest=euler(AIM_YAW, 5.0, -4.2))
    return move(at(mo.trunk(f)[2], b["held"][:3, 3]) + AIM_SHIFT)


def _stand(pose) -> dict:
    out = {}
    for side, row in ((1, pose.foot_l), (-1, pose.foot_r)):
        out[side] = move((row[0] * side, row[1], row[2])) @ turn("Z", row[4] * side) @ turn("X", row[3])
    return out


def shoot(frame: float) -> Frame:
    return aim(frame * 48.0 / 30.0, recoil(frame), recoil(frame - 0.7))


def idle(frame: float) -> Frame:
    """At ease with the gun across the chest: one slow breath, the weight rolls from foot to foot, a look around."""
    b = base("hold")
    p = TAU * frame / 48.0
    breath, shift = 0.5 - 0.5 * math.cos(p), math.sin(p - 0.5)
    hips = euler(-6.0, 1.0, 2.4 * shift)
    chest = euler(0.0, -1.6 * breath, -1.2 * shift) @ b["turn"]
    f = Frame(offset=plus(b["pose"].hips, (0.0100 * shift, 0.0, -0.002 - 0.0025 * abs(shift) ** 1.5 + 0.003 * breath)), hips=hips, chest=chest,
              head=euler(6.0 + 5.0 * math.sin(p + 0.9), 1.0 - 1.5 * breath, -1.6 * shift), feet=_stand(b["pose"]),
              shrug={s: plus(v, (0.0, 0.0, 0.0035 * breath)) for s, v in b["shrug"].items()}, elbow=b["elbow"])
    f.gun = mo.trunk(f)[2] @ move((0.002, 0.004 - 0.0015 * breath, 0.003 * breath)) @ b["held"]
    return f


# --- running -------------------------------------------------------------------------------------
def _legs(phase: float, turned: float = 0.0, right: float = 0.85) -> dict:
    """turned: how far the hips face aside on average; each foot then runs a little ahead of or behind the middle.
    right: the right knee's lift against the left one's; it has to stay below the hand with the gun."""
    out = {}
    for side, u in ((1, phase), (-1, phase + 0.5)):
        y, clear, pitch = mo.stride(u, 1.0 if side > 0 else right)
        free = max(math.sin(TAU * (u - 0.46)), 0.0)  # the passing foot swings out round the standing leg
        reach = 0.054 * side * math.sin(math.radians(turned))
        out[side] = mo.foot(0.058 + 0.050 * free, y + reach, clear, pitch, 4.0 + 8.0 * free, side)
    return out


def _bounce(phase: float) -> float:
    """-1 when the standing leg is most loaded, +1 at the top of the flight."""
    return -math.cos(2.0 * TAU * (phase - mo.CONTACT / 2.0))


def _spring(phase: float) -> tuple:
    """The chest goes on for a moment when the hips stop, and the head after it."""
    return 0.0040 * _bounce(phase - 0.05), 0.0035 * _bounce(phase - 0.09)


def run_aim(frame: float, r: float = 0.0, late: float | None = None) -> Frame:
    """The legs run flat out, the chest rides on top, and arms and neck take up the rest: gun and eyes stay level."""
    b = base("shoot")
    phase = frame / RUN
    p, up = TAU * phase, _bounce(phase)
    swing, side = math.cos(p + 0.25), math.cos(p - TAU * mo.CONTACT / 2.0)
    yaw = RUN_HIPS - 6.0 * swing
    f = Frame(offset=(0.007 * side, -0.006, -0.021 + 0.014 * up), hips=euler(yaw, 9.0, 3.2 * side),
              chest=euler(RUN_YAW + 1.5 * swing, 11.0 - 1.4 * _bounce(phase - 0.06), -2.0 - 1.8 * side),
              head=euler(-2.0, 2.0 + 1.6 * _bounce(phase - 0.10), 1.2 * side), feet=_legs(phase, RUN_HIPS, 0.75),
              shrug=b["shrug"], elbow=b["elbow"], stretch=_spring(phase))
    # The gun hangs where the chest holds it on average and follows a part of the bounce.
    drift = at(mo.trunk(f)[2], b["held"][:3, 3]) - _run_place()
    f.gun = move(_run_place() + RUN_SHIFT + drift * np.array([0.35, 0.75, 0.65]))
    f.gun = f.gun @ turn("X", 0.7 * up)
    return kicked(f, r, late)


@functools.lru_cache(maxsize=1)
def _run_place() -> np.ndarray:
    """Where the chest would hold the gun's grip in the middle of the run."""
    f = Frame(offset=(0.0, -0.006, -0.021), hips=euler(RUN_HIPS, 9.0, 0.0), chest=euler(RUN_YAW, 11.0, -2.0))
    return at(mo.trunk(f)[2], base("shoot")["held"][:3, 3])


def run_shoot(frame: float) -> Frame:
    return run_aim(frame, recoil(frame), recoil(frame - 0.7))


def run(frame: float) -> Frame:
    """Flat out with the gun low in the right hand; the free left arm pumps against the left leg."""
    b = base("run_hold")
    phase = frame / RUN
    p, up = TAU * phase, _bounce(phase)
    swing, side = math.cos(p + 0.25), math.cos(p - TAU * mo.CONTACT / 2.0)
    yaw = -7.0 * swing
    f = Frame(offset=(0.008 * side, -0.010, -0.021 + 0.014 * up), hips=euler(yaw, 12.0, 3.6 * side),
              chest=euler(9.0 * swing, 17.0 - 1.8 * _bounce(phase - 0.06), -2.2 * side),
              head=euler(-1.0 * swing, 4.0 + 2.0 * _bounce(phase - 0.10), 1.4 * side), feet=_legs(phase), fist=True, stretch=_spring(phase))
    chest = mo.trunk(f)[2]
    carry = move((-0.004, 0.008 * swing, 0.010 + 0.006 * _bounce(phase - 0.10))) @ b["held"]
    f.gun = chest @ carry
    # Its barrel stays closer to the lane than the shoulders do.
    grip = f.gun[:3, 3].copy()
    f.gun[:3, 3] = 0.0
    f.gun = move(grip) @ mix(f.gun, turn("Z", -11.0) @ turn("X", -2.0 - 4.0 * swing), 0.70)
    f.shrug = {1: (0.0, -0.004 + 0.012 * swing, 0.003 * up), -1: plus(b["shrug"][-1], (0.0, -0.005 * swing, 0.0))}
    f.hands, f.elbow = {1: free_arm(swing, f.shrug[1])}, {1: (0.7, 0.8, -0.3), -1: b["elbow"][-1]}
    return f


def free_arm(swing: float, shrug: tuple) -> np.ndarray:
    """The left arm by its joint angles: +1 with the elbow far back, -1 with the fist up before the chest."""
    upper = turn("X", 6.0 + 46.0 * swing) @ turn("Y", -20.0)  # out from the body, then swung about the shoulder
    down = upper[:3, :3] @ np.array([0.0, 0.0, -1.0])
    bend = 78.0 - 16.0 * swing
    hinge = upper[:3, :3] @ np.array([1.0, 0.0, 0.0])
    fore = (turn(hinge, -bend)[:3, :3]) @ down
    fore = turn("Z", -18.0 * (0.5 - 0.5 * swing))[:3, :3] @ fore  # in front the fist comes towards the middle
    shoulder = sk.rest().arms[1][0] + np.asarray(shrug)
    wrist = shoulder + down * 0.082 + fore * 0.076
    x = Vector(fore).normalized()
    z = -Vector(poses.RUN_HOLD.hand_l[1])
    z = (z - x * z.dot(x)).normalized()
    y = z.cross(x)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = x, y, z, wrist
    return m


# --- once ----------------------------------------------------------------------------------------
def _path(rows: tuple, t: float) -> np.ndarray:
    """Smooth lookup without overshoot in rows of (frame, values...)."""
    from scipy.interpolate import PchipInterpolator

    table = np.array(rows, float)
    return PchipInterpolator(table[:, 0], table[:, 1:])(np.clip(t, table[0, 0], table[-1, 0]))


def hit(frame: float) -> Frame:
    """A punch to the chest: he snaps back in two frames, the head a frame later, and is back behind the gun."""
    f = aim(0.0)
    body, head = (float(_path(((0, 0), (1, 0.70), (2, 1.0), (3, 0.92), (5, 0.42), (7, 0.05), (8, 0)), t)[0]) for t in (frame, max(frame - 0.6, 0.0) * 8 / 7.4))
    f.offset = plus(f.offset, (0.0, 0.020 * body, -0.010 * body))
    f.hips = turn("X", -7.0 * body) @ f.hips
    held = np.linalg.inv(mo.trunk(aim(0.0))[2]) @ move((0.0, 0.010 * body, 0.0)) @ f.gun
    f.chest = turn("X", -17.0 * body) @ turn("Z", 7.0 * body) @ f.chest
    f.head = turn("X", -20.0 * head) @ turn("Y", 5.0 * head) @ f.head
    f.shrug = {1: plus(f.shrug[1], (0.0, 0.0, 0.004 * body)), -1: plus(f.shrug[-1], (0.0, 0.012 * body, 0.010 * body))}
    f.gun = mo.trunk(f)[2] @ held
    return f


# Defeat: frame, hips y, hips z (heights of the hip pivot), trunk lean (backwards negative), head lean.
FALL = ((0, 0.000, 0.277, 4.0, 1.5), (1.5, 0.012, 0.268, -9.0, -14.0), (3, 0.010, 0.292, -20.0, -26.0), (6, -0.030, 0.345, -46.0, -36.0),
        (9, -0.085, 0.255, -72.0, -58.0), (11, -0.110, 0.182, -86.0, -88.0), (13, -0.118, 0.202, -80.0, -72.0),
        (15.5, -0.122, 0.180, -87.0, -89.0), (18, -0.122, 0.184, -85.0, -84.0), (21, -0.122, 0.180, -87.0, -89.0), (24, -0.122, 0.180, -87.0, -89.0))
# Frame, how far the arms are thrown off the gun (0 aiming, 1 flung out), how far the legs are up from the pelvis, their spread.
# The arms let go from the first frame on, or the left one turns by 70 degrees within a single frame.
LIMP = ((0, 0.0, 0.0, 0.0), (1, 0.10, 0.0, 0.0), (2, 0.23, 0.0, 0.0), (4, 0.50, 0.18, 0.24), (7, 0.86, 0.58, 0.6), (9, 1.0, 0.95, 0.8),
        (11, 0.95, 1.15, 1.0), (13.5, 1.0, 0.80, 1.1), (17, 1.0, -0.25, 1.2), (18.5, 1.0, -0.13, 1.2), (20.5, 1.0, -0.26, 1.2), (24, 1.0, -0.26, 1.2))


def defeat(frame: float) -> Frame:
    """Knocked off his feet: a hop, both boots in the air, flat on the pack with one small bounce, and still."""
    start = aim(0.0)
    y, z, lean, nod = _path(FALL, frame)
    fling, kick, spread = _path(LIMP, frame)
    turned = min(frame / 9.0, 1.0)
    f = Frame(offset=(0.0, y, z - 0.30), fist=False, shrug={s: tuple(np.array(v) * (1 - fling)) for s, v in start.shrug.items()})
    f.hips = turn("X", lean - 4.0) @ mix(start.hips, euler(-4.0, 4.0, 0.0), mo.ease(turned))
    f.chest = turn("X", lean - 4.0) @ mix(start.chest, euler(-6.0, 5.0, 0.0), mo.ease(turned))
    f.head = turn("X", nod - 1.5) @ mix(start.head, euler(8.0, 4.0, 5.0), mo.ease(turned))
    f.elbow = {s: tuple(np.array(v) * (1 - fling) + np.array([0.6 * s, 0.9, -0.2]) * fling) for s, v in start.elbow.items()}
    f.hands = _flung(start, fling)
    f.feet = _tossed(f, start, mo.ease((frame - 1.0) / 3.4), kick, spread)
    return f


def _flung(start: Frame, fling: float) -> dict:
    """Both hands in the chest, on their way from the gun to lying beside him."""
    chest, out, blend = mo.trunk(start)[2], {}, mo.ease(fling)
    for side in (1, -1):
        held = np.linalg.inv(chest) @ start.gun @ np.linalg.inv(sk.rest().into[side])
        shoulder = sk.rest().arms[side][0]
        fore = np.array([0.86, 0.30, 0.42] if side > 0 else [-0.66, 0.30, -0.60])  # the gun ends beside him, not across a neighbour
        fore /= np.linalg.norm(fore)
        end = move(shoulder + fore * 0.150) @ _hand(fore, (0.0, 0.25, 1.0) if side < 0 else (0.0, 1.0, 0.0))
        m = mix(held, end, blend)
        m[:3, 3] = held[:3, 3] * (1 - blend) + end[:3, 3] * blend + np.array([0.02 * side, -0.05, 0.05]) * math.sin(math.pi * blend)
        out[side] = m
    return out


def _hand(fingers: np.ndarray, back: tuple) -> np.ndarray:
    """A hand matrix: X along the fingers, Z out of the back of the hand."""
    x = Vector(fingers).normalized()
    z = Vector(back)
    z = (z - x * z.dot(x)).normalized()
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2] = x, z.cross(x), z
    return m


def _tossed(f: Frame, start: Frame, free: float, kick: float, spread: float) -> dict:
    """The feet leave the ground (free) with the pelvis: kick 0 hangs the legs straight from it, 1 throws them up over it."""
    hips, out = mo.trunk(f)[0], {}
    for side in (1, -1):
        hip = np.array([0.068 * side, 0.0, 0.305])
        lift = turn("X", -(8.0 + 62.0 * kick + 8.0 * side * min(max(2.0 * kick, 0.0), 1.0))) @ turn("Y", -13.0 * spread * side)
        leg = lift[:3, :3] @ np.array([0.0, 0.0, -1.0])
        ankle = hip + leg * (0.156 - 0.018 * abs(kick))
        thrown = hips @ move(ankle) @ lift @ turn("X", 12.0) @ turn("Z", 14.0 * side)
        m = mix(start.feet[side], thrown, free)
        m[:3, 3] = start.feet[side][:3, 3] * (1 - free) + thrown[:3, 3] * free
        low = min(at(m, (0.0, y, z))[2] for y, z in poses.SOLE)
        out[side] = move((0.0, 0.0, max(-low, 0.0))) @ m
    return out


CLIPS = {
    "Idle": Clip(48, True, idle),
    "Run": Clip(RUN, True, run, 11.0, mo.SPEED * sk.FPS / RUN),
    "Shoot": Clip(30, True, shoot),
    "RunShoot": Clip(30, True, run_shoot, 11.0, mo.SPEED * sk.FPS / RUN),
    "Hit": Clip(8, False, hit),
    "Defeat": Clip(24, False, defeat),
    "Aim": Clip(48, True, aim),
    "AimKick": Clip(48, True, lambda t: aim(t, 1.0)),
    "RunAim": Clip(RUN, True, run_aim, 11.0, mo.SPEED * sk.FPS / RUN),
    "RunAimKick": Clip(RUN, True, lambda t: run_aim(t, 1.0), 11.0, mo.SPEED * sk.FPS / RUN),
}


@functools.lru_cache(maxsize=None)
def bodies(name: str) -> tuple:
    """(body, miss) for every key of a clip, with the pack and the cape following late."""
    clip = CLIPS[name]
    times = [k % clip.frames if clip.loop else k for k in range(clip.frames + 1)]
    frames = [clip.make(float(t)) for t in times]
    chests = [mo.trunk(f)[2] for f in frames]
    rows = [mo.follow(s, chests, [lift] * len(chests), clip.loop) for s, lift in ((mo.PACK, 0.12 * clip.lift), (mo.CAPE, clip.lift))]
    for f, pack, cape in zip(frames, *rows):
        f.pack, f.cape = pack, cape
    return tuple(mo.body(f) for f in frames)


@functools.lru_cache(maxsize=None)
def deltas(name: str) -> tuple:
    return tuple(sk.deltas(b) for b, _ in bodies(name))
