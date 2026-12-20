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
    foot_l: tuple = (spec.ANKLE_X, 0.0, spec.ANKLE_Z, 0.0, spec.FOOT_TOE_OUT_DEG)
    foot_r: tuple = (spec.ANKLE_X, 0.0, spec.ANKLE_Z, 0.0, spec.FOOT_TOE_OUT_DEG)
    # Arms: None hangs the arm in the A-pose; otherwise a wrist target in the torso frame.
    wrist_l: tuple | None = None
    wrist_r: tuple | None = None
    # Hands: (finger direction, palm normal) in the torso frame; None follows the forearm.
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


@dataclass
class Rig:
    pose: Pose
    torso: Matrix = field(default_factory=Matrix)
    head: Matrix = field(default_factory=Matrix)
    gun: Matrix | None = None
    arms: dict = field(default_factory=dict)  # side -> (shoulder, elbow, wrist, hand matrix)
    miss: dict = field(default_factory=dict)  # limb -> metres its end fell short of the target
    legs: dict = field(default_factory=dict)  # side -> (hip, knee, ankle, foot matrix)


GRIP_LOCAL = Vector((0.0, 0.012, -0.040))
FORE_LOCAL = Vector((0.0, -0.105, -0.030))


def gun_matrix(place: tuple) -> Matrix:
    position, yaw, pitch, roll = place
    scale = Matrix.Diagonal((spec.GUN_SCALE,) * 3 + (1.0,))
    return Matrix.Translation(position) @ rot("Z", yaw) @ rot("X", pitch) @ rot("Y", roll) @ scale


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
        gun = rig.gun.to_3x3().normalized()
        forward, up, right = gun @ Vector((0, -1, 0)), gun @ Vector((0, 0, 1)), gun @ Vector((-1, 0, 0))
        if side < 0:
            # Pistol grip: the palm lies on the outer side of the handle, fingers forward.
            centre = rig.gun @ GRIP_LOCAL
            fingers, palm = forward, -right
            wrist = centre + right * 0.034 - forward * 0.034 - up * 0.006
        else:
            # Fore grip: the hand cups the handguard from below, fingers across the barrel.
            centre = rig.gun @ FORE_LOCAL
            fingers, palm = right * 0.94 + forward * 0.34, up
            wrist = centre - fingers.normalized() * 0.040 - up * 0.030
        pole = out * 0.8 + rotation @ Vector((0.0, 0.35, -0.9))
        wanted = wrist
        elbow, wrist = two_bone(shoulder, wrist, spec.UPPER_ARM, spec.FOREARM, pole)
        rig.miss[f"arm{side}"] = (wanted - wrist).length
    elif target is None:
        a = math.radians(spec.A_POSE_ARM_DEG)
        direction = rotation @ Vector((math.sin(a) * side, -0.04, -math.cos(a)))
        wrist = shoulder + direction * (spec.UPPER_ARM + spec.FOREARM) * 0.985
        elbow, wrist = two_bone(shoulder, wrist, spec.UPPER_ARM, spec.FOREARM,
                                rotation @ Vector((side * 0.5, 1.0, 0.0)))
        fingers, palm = None, None
    else:
        wrist = torso @ Vector((target[0], target[1], target[2]))
        pole = rotation @ Vector((side * 0.9, 0.6, -0.5))
        elbow, wrist = two_bone(shoulder, wrist, spec.UPPER_ARM, spec.FOREARM, pole)
        fingers, palm = (None, None) if hand is None else (rotation @ Vector(hand[0]),
                                                             rotation @ Vector(hand[1]))
    if fingers is None:
        fingers = (wrist - elbow).normalized()
        palm = -out
    x = fingers.normalized()
    z = -(palm - x * palm.dot(x)).normalized()
    rig.arms[side] = (shoulder, elbow, wrist, basis(x, z.cross(x), z, wrist))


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
    rig.head = (rig.torso @ Matrix.Translation(neck) @ rot("Z", yaw) @ rot("X", pitch)
                @ rot("Y", roll) @ Matrix.Translation(-neck))
    if pose.gun is not None:
        rig.gun = rig.torso @ gun_matrix(pose.gun)
    for side in (1, -1):
        _arm(rig, side)
        _leg(rig, side)
    return rig
