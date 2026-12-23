"""Poses for the R3 master model.

There is no armature. A pose gives the body's rigid frames (torso, head, hands, feet, weapon) and
the limb tubes are generated between the joints, so no skin weights can collapse. The cage has
the same vertex order in every pose, which is what a later vertex-animation bake needs.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from mathutils import Matrix, Vector

from . import spec


def rot(axis: str, degrees: float) -> Matrix:
    return Matrix.Rotation(math.radians(degrees), 4, axis)


def basis(x: Vector, y: Vector, z: Vector, origin: Vector) -> Matrix:
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = origin
    return m


def frame_from(origin: Vector, z_axis: Vector, x_hint: Vector) -> Matrix:
    z = z_axis.normalized()
    x = (x_hint - z * x_hint.dot(z)).normalized()
    return basis(x, z.cross(x), z, origin)


def two_bone(root: Vector, target: Vector, l1: float, l2: float, pole: Vector):
    """Returns (mid joint, end) for a two segment limb. The end stops short of an unreachable
    target, so a pose can never stretch a limb."""
    to = target - root
    dist = min(max(to.length, abs(l1 - l2) + 1e-4), (l1 + l2) * 0.998)
    direction = to.normalized()
    cos_a = (l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist)
    sin_a = math.sqrt(max(1.0 - cos_a * cos_a, 0.0))
    perp = pole - direction * pole.dot(direction)
    perp = perp.normalized() if perp.length > 1e-6 else direction.orthogonal().normalized()
    mid = root + direction * (l1 * cos_a) + perp * (l1 * sin_a)
    return mid, root + direction * dist


@dataclass
class Pose:
    """Everything is in metres and degrees, in the world unless a field says otherwise."""

    name: str = "a_pose"
    hips: tuple = (0.0, 0.0, 0.0)  # offset of the pelvis from its rest position
    lean: float = 0.0  # torso pitch, forward positive
    twist: float = 0.0  # torso yaw, turning to the character's left positive
    roll: float = 0.0
    head: tuple = (0.0, 0.0, 0.0)  # pitch (down positive), yaw, roll relative to the torso
    # Feet: ankle position (x is mirrored for the right foot), pitch (toe down positive), yaw.
    foot_l: tuple = (spec.ANKLE_X, 0.014, spec.ANKLE_Z, 0.0, spec.FOOT_TOE_OUT_DEG)
    foot_r: tuple = (spec.ANKLE_X, 0.014, spec.ANKLE_Z, 0.0, spec.FOOT_TOE_OUT_DEG)
    # Arms: None hangs the arm in the A-pose; otherwise a wrist target in the torso frame.
    wrist_l: tuple | None = None
    wrist_r: tuple | None = None
    # Hands: (finger direction, palm normal) in the torso frame; None follows the forearm, and so do the
    # fingers alone when only the palm normal is given.
    hand_l: tuple | None = None
    hand_r: tuple | None = None
    curl_l: float = 0.25
    curl_r: float = 0.25
    # Weapon: None, or (position, yaw, pitch, roll) of the grip in the torso frame.
    gun: tuple | None = None
    grip_r: bool = False  # the right hand takes the pistol grip
    grip_l: bool = False  # the left hand takes the fore grip
    cape_lift: float = 0.0  # raises the front lobes when the arms come forward
    # Shoulders may come forward or up a little, in the torso frame, as a real shoulder does.
    shrug_l: tuple = (0.0, 0.0, 0.0)
    shrug_r: tuple = (0.0, 0.0, 0.0)
    # R5: where the elbows point, as a direction in the torso frame (None keeps the default).
    elbow_l: tuple | None = None
    elbow_r: tuple | None = None


@dataclass
class Rig:
    pose: Pose
    torso: Matrix = field(default_factory=Matrix)
    head: Matrix = field(default_factory=Matrix)
    gun: Matrix | None = None
    arms: dict = field(default_factory=dict)  # side -> (shoulder, elbow, wrist, hand matrix)
    miss: dict = field(default_factory=dict)  # limb -> metres its end fell short of the target
    legs: dict = field(default_factory=dict)  # side -> (hip, knee, ankle, foot matrix)
    grips: dict = field(default_factory=dict)  # side -> Grasp, for a hand that holds the gun
    bend: dict = field(default_factory=dict)  # side -> wrist bend in degrees


@dataclass
class Handle:
    """A bar on the gun that a hand closes round, in gun coordinates."""

    centre: tuple  # the middle of the fist on the bar's axis
    fingers: tuple  # the way the fingers point along the side of the bar where the palm lies
    outward: tuple  # from the bar's axis to the palm
    half: tuple  # half size of the bar along fingers and along outward
    corner: float  # corner radius of its section
    turns: tuple  # how far the fist may turn about the bar, degrees (positive: wrist further round behind)
    rest: float  # the turn it prefers
    slants: tuple = (-12.0, 12.0)  # how far the fingers may run askew, degrees, towards the thumb positive


@dataclass
class Grasp:
    """The held bar's section in the hand's own XZ plane; hands.py wraps the fingers round it."""

    centre: tuple  # (x, z)
    half: tuple  # along its own two axes
    corner: float
    turn: float  # radians from the hand's X axis to the bar's fingers axis
    slant: float = 0.0  # radians the fingers lean along the bar, towards the thumb
    into: Matrix | None = None  # gun coordinates to the hand's own


# The two places parts5/gun.py offers to the hands (its pistol grip slants, so the fist follows).
GRIP = Handle(centre=(0.0, 0.0231, -0.0823), fingers=(0.0, -0.956, -0.292), outward=(-1.0, 0.0, 0.0),
              half=(0.0310, 0.0190), corner=0.0140, turns=(-20.0, 48.0), rest=18.0, slants=(-12.0, 24.0))
FORE = Handle(centre=(0.0, -0.1000, -0.0060), fingers=(-1.0, 0.0, 0.0), outward=(0.0, 0.0, -1.0),
              half=(0.0265, 0.0415), corner=0.0130, turns=(0.0, 42.0), rest=12.0, slants=(-6.0, 20.0))
GRIP_LOCAL = Vector(GRIP.centre)
FORE_LOCAL = Vector(FORE.centre)
PALM = 0.0225  # half thickness of the palm: the wrist's line lies this far off the bar
PALM_REACH = 0.030  # wrist to the middle of the palm


def gun_matrix(place: tuple) -> Matrix:
    position, yaw, pitch, roll = place
    return Matrix.Translation(position) @ rot("Z", yaw) @ rot("X", pitch) @ rot("Y", roll)


def _grasp(gun: Matrix, handle: Handle, turn_deg: float, slant_deg: float = 0.0):
    """Hand axes, wrist and Grasp for a fist on handle, turned about the bar and run askew along it."""
    turn, slant = math.radians(turn_deg), math.radians(slant_deg)
    r3 = gun.to_3x3()
    along, out = r3 @ Vector(handle.fingers), r3 @ Vector(handle.outward)
    c, s = math.cos(turn), math.sin(turn)
    x, z = along * c + out * s, out * c - along * s
    # The thumb's side of the bar: forward under the barrel, up on the pistol grip.
    axis = r3 @ (Vector((0.0, -1.0, 0.0)) if handle is FORE else Vector((0.0, -0.292, 0.956)))
    x = x * math.cos(slant) + axis * math.sin(slant)
    (a, b), r = handle.half, handle.corner
    support = (a - r) * abs(s) + (b - r) * abs(c) + r
    depth = support + PALM - 0.0015
    wrist = gun @ Vector(handle.centre) - x * PALM_REACH + z * depth
    return x, z, wrist, Grasp((PALM_REACH, -depth), handle.half, r, turn, slant)


def _take(rig: Rig, side: int, handle: Handle, shoulder: Vector, pole: Vector):
    """Finds the fist's turn and slant that keep the wrist straightest, on a shrinking 5 x 5 grid."""

    def cost(turn: float, slant: float) -> float:
        x, _, wanted, _ = _grasp(rig.gun, handle, turn, slant)
        elbow, wrist = two_bone(shoulder, wanted, spec.UPPER_ARM, spec.FOREARM, pole)
        bend = math.degrees((wrist - elbow).angle(x))
        short = (wanted - wrist).length * 4e4
        return bend**2 + 0.12 * (turn - handle.rest) ** 2 + 0.25 * slant**2 + short**2

    turn, slant = (sum(handle.turns) / 2, sum(handle.slants) / 2)
    reach_t, reach_s = (handle.turns[1] - handle.turns[0]) / 2, (handle.slants[1] - handle.slants[0]) / 2
    for _ in range(5):
        grid = [(min(max(turn + reach_t * i / 2, handle.turns[0]), handle.turns[1]),
                 min(max(slant + reach_s * j / 2, handle.slants[0]), handle.slants[1]))
                for i in range(-2, 3) for j in range(-2, 3)]
        turn, slant = min(grid, key=lambda g: cost(*g))
        reach_t, reach_s = reach_t * 0.45, reach_s * 0.45
    x, z, wanted, grasp = _grasp(rig.gun, handle, turn, slant)
    elbow, wrist = two_bone(shoulder, wanted, spec.UPPER_ARM, spec.FOREARM, pole)
    rig.miss[f"arm{side}"] = (wanted - wrist).length
    rig.grips[side] = grasp
    return elbow, wrist, x, -z


def _arm(rig: Rig, side: int) -> None:
    pose = rig.pose
    torso = rig.torso
    shrug = Vector(pose.shrug_l if side > 0 else pose.shrug_r)
    shoulder = torso @ (Vector((spec.SHOULDER[0] * side, spec.SHOULDER[1], spec.SHOULDER[2])) + shrug)
    target = pose.wrist_l if side > 0 else pose.wrist_r
    hand = pose.hand_l if side > 0 else pose.hand_r
    grip = pose.grip_l if side > 0 else pose.grip_r
    rotation = torso.to_3x3()
    out = rotation @ Vector((float(side), 0.0, 0.0))
    if grip and rig.gun is not None:
        pole = out * 0.8 + rotation @ Vector((0.0, 0.35, -0.9))
        elbow_hint = pose.elbow_l if side > 0 else pose.elbow_r
        if elbow_hint is not None:
            pole = rotation @ Vector(elbow_hint)
        elbow, wrist, fingers, palm = _take(rig, side, GRIP if side < 0 else FORE, shoulder, pole)
    elif target is None:
        a = math.radians(spec.A_POSE_ARM_DEG)
        direction = rotation @ Vector((math.sin(a) * side, 0.02, -math.cos(a)))
        wrist = shoulder + direction * (spec.UPPER_ARM + spec.FOREARM) * 0.985
        elbow, wrist = two_bone(shoulder, wrist, spec.UPPER_ARM, spec.FOREARM,
                                rotation @ Vector((side * 0.5, 1.0, 0.0)))
        fingers, palm = None, None
    else:
        wrist = torso @ Vector((target[0], target[1], target[2]))
        elbow_hint = pose.elbow_l if side > 0 else pose.elbow_r
        pole = rotation @ Vector(elbow_hint or (side * 0.9, 0.6, -0.5))
        wanted = wrist
        elbow, wrist = two_bone(shoulder, wrist, spec.UPPER_ARM, spec.FOREARM, pole)
        rig.miss[f"arm{side}"] = (wanted - wrist).length
        fingers, palm = (None, None) if hand is None else (hand[0] and rotation @ Vector(hand[0]),
                                                             rotation @ Vector(hand[1]))
    if fingers is None:
        fingers = (wrist - elbow).normalized()
    if palm is None:
        palm = -out
    x = fingers.normalized()
    rig.bend[side] = math.degrees((wrist - elbow).angle(x))
    z = -(palm - x * palm.dot(x)).normalized()
    rig.arms[side] = (shoulder, elbow, wrist, basis(x, z.cross(x), z, wrist))
    if side in rig.grips:
        rig.grips[side].into = rig.arms[side][3].inverted() @ rig.gun


def _leg(rig: Rig, side: int) -> None:
    foot = rig.pose.foot_l if side > 0 else rig.pose.foot_r
    hip = rig.torso @ Vector((spec.HIP[0] * side, spec.HIP[1], spec.HIP[2]))
    ankle = Vector((foot[0] * side, foot[1], foot[2]))
    pole = rig.torso.to_3x3() @ Vector((side * 0.12, -1.0, 0.1))
    wanted = ankle
    knee, ankle = two_bone(hip, ankle, spec.THIGH, spec.SHIN, pole)
    rig.miss[f"leg{side}"] = (wanted - ankle).length
    matrix = Matrix.Translation(ankle) @ rot("Z", foot[4] * side) @ rot("X", foot[3])
    rig.legs[side] = (hip, knee, ankle, matrix)


def solve(pose: Pose) -> Rig:
    rig = Rig(pose)
    pivot = Vector(spec.HIP_PIVOT)
    rig.torso = (Matrix.Translation(pivot + Vector(pose.hips)) @ rot("Z", pose.twist)
                 @ rot("X", pose.lean) @ rot("Y", pose.roll) @ Matrix.Translation(-pivot))
    neck = Vector(spec.NECK_PIVOT)
    pitch, yaw, roll = pose.head
    rig.head = (rig.torso @ Matrix.Translation(neck + Vector((0.0, 0.0, spec.HEAD_LIFT))) @ rot("Z", yaw) @ rot("X", pitch)
                @ rot("Y", roll) @ Matrix.Translation(-neck))
    if pose.gun is not None:
        rig.gun = rig.torso @ gun_matrix(pose.gun)
    for side in (1, -1):
        _arm(rig, side)
        _leg(rig, side)
    return rig
