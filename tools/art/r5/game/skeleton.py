"""The R5 soldier's armature: rest pose, posed bones from joints, controllers and the bake to plain keys.

A pose is described by a Body: the world matrices of the rigid parts and the joints of the limbs. deltas() turns
it into one matrix per output bone that moves rest-pose vertices to their posed place, so weights and clips can be
tested with numpy alone. The armature in Blender gives the same matrices through IK constraints.

Limb bones only swing, they never twist against their parent: the sleeve and the trouser leg are round and
their twist is hidden inside the cuffs, while a twisted elbow ring would narrow like a wrung cloth.
"""

from __future__ import annotations

import functools
import math
from dataclasses import dataclass, field

import bpy
import numpy as np
from mathutils import Matrix, Vector

from bust import spec
from bust.rig import Rig, solve, two_bone
from parts5 import poses

FPS = 30
SIDES = ((1, "L"), (-1, "R"))
SPINE_Z, CHEST_Z, NECK_Z = 0.385, 0.440, 0.525
PACK_PIVOT = (0.0, 0.085, 0.470)  # where the pack hangs from the shoulder straps
CAPE_PIVOT = (0.0, 0.086, 0.522)  # the cape's neck edge at the back
# The gun's own coordinates, measured on parts5/gun.py: the middle of the muzzle's front face.
MUZZLE = (0.0, -0.2326, 0.0117)

# name: parent. The first 22 are the contract's; the reasons for the others:
#   pack          bounces late, on its own
#   palm, fist    the left glove exists twice, open for the fore grip and closed for the run
# Half-turning helper bones at knee and elbow were tried and left out: with the fitted weights (weights.py) the
# narrowest section of a knee closed to 129 degrees is 0.96 of the high-poly model's, and the mean error did not improve.
PARENTS = {
    "root": None, "hips": "root", "spine": "hips", "chest": "spine", "neck": "chest", "head": "neck",
    "shoulder_L": "chest", "shoulder_R": "chest", "upper_arm_L": "shoulder_L", "upper_arm_R": "shoulder_R",
    "forearm_L": "upper_arm_L", "forearm_R": "upper_arm_R", "hand_L": "forearm_L", "hand_R": "forearm_R",
    "thigh_L": "hips", "thigh_R": "hips", "shin_L": "thigh_L", "shin_R": "thigh_R", "foot_L": "shin_L", "foot_R": "shin_R",
    "weapon": "hand_R", "cape_back": "chest",
    "pack": "chest", "palm_L": "hand_L", "fist_L": "hand_L",
}
BONES = tuple(PARENTS)
INDEX = {name: i for i, name in enumerate(BONES)}


# --- small matrix kit --------------------------------------------------------------------------
def move(p) -> np.ndarray:
    m = np.eye(4)
    m[:3, 3] = p
    return m


def turn(axis, degrees: float) -> np.ndarray:
    return np.array(Matrix.Rotation(math.radians(degrees), 4, axis if isinstance(axis, str) else Vector(axis)))


def about(pivot, m: np.ndarray) -> np.ndarray:
    return move(pivot) @ m @ move(-np.asarray(pivot, float))


def at(m: np.ndarray, p) -> np.ndarray:
    return m[:3, :3] @ np.asarray(p, float) + m[:3, 3]


def arc(a, b) -> np.ndarray:
    """The shortest turn from direction a to b."""
    return np.array(Vector(a).rotation_difference(Vector(b)).to_matrix().to_4x4())


def mix(a: np.ndarray, b: np.ndarray, t: float) -> np.ndarray:
    """The rotation t of the way from a to b."""
    q = Matrix(a).to_quaternion().slerp(Matrix(b).to_quaternion(), t)
    return np.array(q.to_matrix().to_4x4())


def euler(yaw: float, pitch: float, roll: float) -> np.ndarray:
    """A direction to face, then a lean forward and a lean to the left (+) given in the world, all in degrees."""
    return turn("X", pitch) @ turn("Y", roll) @ turn("Z", yaw)


# --- rest pose ---------------------------------------------------------------------------------
@dataclass
class Rest:
    arms: dict  # side -> (shoulder, elbow, wrist, hand matrix)
    legs: dict  # side -> (hip, knee, ankle, foot matrix)
    gun: np.ndarray  # where the gun lies in the right hand
    into: dict  # side -> the gun's matrix in that hand's own coordinates
    grasp: dict  # side -> bust.rig.Grasp, the shape of the gripping glove


def _limb(row) -> tuple:
    return (*(np.array(p, float) for p in row[:3]), np.array(row[3], float))


@functools.lru_cache(maxsize=1)
def rest() -> Rest:
    """The A-pose. Both gloves keep the shape they have in the shooting pose, the one seen most."""
    a, s = solve(poses.A_POSE), solve(poses.SHOOT)
    arms = {side: _limb(a.arms[side]) for side in (1, -1)}
    into = {side: np.array(s.grips[side].into, float) for side in (1, -1)}
    return Rest(arms, {side: _limb(a.legs[side]) for side in (1, -1)}, arms[-1][3] @ into[-1], into,
                {side: s.grips[side] for side in (1, -1)})


# --- a posed body ------------------------------------------------------------------------------
@dataclass
class Body:
    """Matrices of the trunk move rest points to the posed place; limbs are joints plus the end's matrix."""

    hips: np.ndarray
    spine: np.ndarray
    chest: np.ndarray
    neck: np.ndarray
    head: np.ndarray
    arms: dict = field(default_factory=dict)
    legs: dict = field(default_factory=dict)
    pack: np.ndarray = field(default_factory=lambda: np.eye(4))  # relative to the chest
    cape: np.ndarray = field(default_factory=lambda: np.eye(4))
    fist: bool = False  # the left glove shows its closed shape


def from_rig(rig: Rig, by_gun: bool = False) -> Body:
    """A static high-poly pose, whose torso is one rigid piece. by_gun places the gripping hands as the clips do: the gun
    stays where it is and the gloves keep their one shape, while the high-poly fist turns a little about the grip."""
    torso = np.array(rig.torso, float)
    head = np.array(rig.head, float) @ move((0.0, 0.0, -spec.HEAD_LIFT))
    arms = {s: _limb(rig.arms[s]) for s in (1, -1)}
    for side in rig.grips if by_gun else ():
        hand = np.array(rig.gun, float) @ np.linalg.inv(rest().into[side])
        shoulder, elbow = arms[side][:2]
        mid, end = two_bone(Vector(shoulder), Vector(hand[:3, 3]), spec.UPPER_ARM, spec.FOREARM, Vector(elbow - shoulder))
        arms[side] = (shoulder, np.array(mid), np.array(end), hand)
    return Body(torso, torso, torso, torso, head, arms,
                {s: _limb(rig.legs[s]) for s in (1, -1)}, fist=1 not in rig.grips)


def _swing(parent: np.ndarray, rest_a, rest_b, a, b) -> np.ndarray:
    """A bone that leaves its parent by the shortest turn that points it from a to b."""
    along = parent[:3, :3] @ (rest_b - rest_a)
    r = np.eye(4)
    r[:3, :3] = (arc(along, b - a) @ parent)[:3, :3]
    return move(a) @ r @ move(-rest_a)


def deltas(body: Body) -> dict:
    """Output bone -> matrix that moves rest-pose vertices to the pose."""
    base = rest()
    out = {"root": np.eye(4), "hips": body.hips, "spine": body.spine, "chest": body.chest, "neck": body.neck,
           "head": body.head, "pack": body.chest @ body.pack, "cape_back": body.chest @ body.cape}
    for side, tag in SIDES:
        ra, a = base.arms[side], body.arms[side]
        shrug = at(np.linalg.inv(body.chest), a[0]) - ra[0]
        out[f"shoulder_{tag}"] = body.chest @ move(shrug)
        out[f"upper_arm_{tag}"] = _swing(body.chest, ra[0], ra[1], a[0], a[1])
        out[f"forearm_{tag}"] = _swing(out[f"upper_arm_{tag}"], ra[1], ra[2], a[1], a[2])
        out[f"hand_{tag}"] = a[3] @ np.linalg.inv(ra[3])
        rl, g = base.legs[side], body.legs[side]
        out[f"thigh_{tag}"] = _swing(body.hips, rl[0], rl[1], g[0], g[1])
        out[f"shin_{tag}"] = _swing(out[f"thigh_{tag}"], rl[1], rl[2], g[1], g[2])
        out[f"foot_{tag}"] = g[3] @ np.linalg.inv(rl[3])
    out["weapon"] = out["hand_R"]
    wrist = base.arms[1][2]
    hide = move(wrist) @ np.diag((0.0, 0.0, 0.0, 1.0)) @ move(-wrist)
    out["palm_L"] = out["hand_L"] @ (hide if body.fist else np.eye(4))
    out["fist_L"] = out["hand_L"] @ (np.eye(4) if body.fist else hide)
    return {name: out[name] for name in BONES}


# --- rest bones --------------------------------------------------------------------------------
def _bone(head, tail, x_hint) -> np.ndarray:
    """A bone's rest matrix: Y runs along it, X stays near x_hint."""
    head, tail = np.asarray(head, float), np.asarray(tail, float)
    y = (tail - head) / np.linalg.norm(tail - head)
    x = np.asarray(x_hint, float) - y * (np.asarray(x_hint, float) @ y)
    x /= np.linalg.norm(x)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = x, y, np.cross(x, y), head
    return m


@functools.lru_cache(maxsize=1)
def rest_bones() -> dict:
    """Bone -> (rest matrix in the armature, length)."""
    base, right = rest(), (1.0, 0.0, 0.0)
    neck = np.array(spec.NECK_PIVOT) + (0.0, 0.0, spec.HEAD_LIFT)
    rows = {
        "root": ((0, 0, 0), (0, 0, 0.12), right), "hips": (spec.HIP_PIVOT, (0, 0, SPINE_Z), right),
        "spine": ((0, 0, SPINE_Z), (0, 0, CHEST_Z), right), "chest": ((0, 0, CHEST_Z), (0, 0, NECK_Z), right),
        "neck": ((0, 0, NECK_Z), neck, right), "head": (neck, neck + (0, 0, 0.27), right),
        "cape_back": (CAPE_PIVOT, (0, 0.140, 0.440), right),
        "pack": (PACK_PIVOT, (0, PACK_PIVOT[1], 0.330), right),
    }
    for side, tag in SIDES:
        s, e, w, hand = base.arms[side]
        h, k, a, foot = base.legs[side]
        front = (0.0, -1.0, 0.0)
        rows[f"shoulder_{tag}"] = ((0.030 * side, 0.0, 0.486), s, front)
        # X is the hinge's axis, so Blender's solver can bend elbow and knee about it alone.
        rows[f"upper_arm_{tag}"], rows[f"forearm_{tag}"] = ((*row, np.cross(e - s, w - e)) for row in ((s, e), (e, w)))
        rows[f"hand_{tag}"] = (w, w + hand[:3, 0] * 0.07, hand[:3, 2])
        rows[f"thigh_{tag}"], rows[f"shin_{tag}"] = ((*row, np.cross(k - h, a - k)) for row in ((h, k), (k, a)))
        rows[f"foot_{tag}"] = (a, a - foot[:3, 1] * 0.10, right)
    rows["palm_L"], rows["fist_L"] = rows["hand_L"], rows["hand_L"]
    rows["weapon"] = (base.gun[:3, 3], at(base.gun, (0.0, MUZZLE[1], 0.0)), base.gun[:3, 0])
    return {name: (_bone(*rows[name]), float(np.linalg.norm(np.subtract(rows[name][1], rows[name][0])))) for name in BONES}


def muzzle_rest() -> np.ndarray:
    """The muzzle in the rest pose, Blender axes."""
    return at(rest().gun, MUZZLE)


def basis(posed: dict) -> dict:
    """Bone -> its matrix_basis for the posed deltas."""
    bones, out = rest_bones(), {}
    for name, parent in PARENTS.items():
        m = bones[name][0]
        if parent is None:
            out[name] = np.linalg.inv(m) @ posed[name] @ m
        else:
            p = bones[parent][0]
            # A hidden glove hangs from hand_L, which is never scaled, so every parent can be inverted.
            out[name] = np.linalg.inv(np.linalg.inv(p) @ m) @ np.linalg.inv(posed[parent] @ p) @ posed[name] @ m
    return out


# --- Blender armature --------------------------------------------------------------------------
CONTROLS = ("ctrl_hand_L", "ctrl_hand_R", "ctrl_foot_L", "ctrl_foot_R",
            "pole_elbow_L", "pole_elbow_R", "pole_knee_L", "pole_knee_R")
POLE_REACH = 0.16


def pole_point(root, mid, end) -> np.ndarray:
    """A pole target for the joint mid, straight out from the line root-end."""
    along = (end - root) / np.linalg.norm(end - root)
    out = (mid - root) - along * ((mid - root) @ along)
    size = np.linalg.norm(out)
    return mid + out / size * POLE_REACH if size > 1e-7 else mid + np.array([0.0, POLE_REACH, 0.0])


def controls(body: Body) -> dict:
    """Controller -> world matrix. The left hand's stays at rest while that hand follows the gun."""
    bones, posed, out = rest_bones(), deltas(body), {}
    for side, tag in SIDES:
        for part in ("hand", "foot"):
            out[f"ctrl_{part}_{tag}"] = posed[f"{part}_{tag}"] @ bones[f"{part}_{tag}"][0]
        out[f"pole_elbow_{tag}"] = move(pole_point(*body.arms[side][:3]))
        out[f"pole_knee_{tag}"] = move(pole_point(*body.legs[side][:3]))
    if not body.fist:
        out["ctrl_hand_L"] = bones["hand_L"][0]
    return out


def _edit_bone(arm, name: str, matrix: np.ndarray, length: float, deform: bool) -> None:
    bone = arm.data.edit_bones.new(name)
    bone.head, bone.tail = (0, 0, 0), (0, length, 0)
    bone.matrix = Matrix(matrix)
    bone.length = length
    bone.use_deform = deform


def build_armature(name: str = "infantry_r5_rig"):
    """The output bones, the eight controllers and the constraints between them, in the rest pose."""
    data = bpy.data.armatures.new(name)
    arm = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for bone, (matrix, length) in rest_bones().items():
        _edit_bone(arm, bone, matrix, length, True)
    neutral = controls(rest_body())
    for bone in CONTROLS:
        _edit_bone(arm, bone, neutral[bone], 0.05, False)
    for bone, parent in PARENTS.items():
        if parent:
            data.edit_bones[bone].parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    group = data.collections.new("controllers")
    for bone in CONTROLS:
        group.assign(data.bones[bone])
    for pose_bone in arm.pose.bones:
        pose_bone.rotation_mode = "QUATERNION"
    _constrain(arm)
    return arm


def rest_body() -> Body:
    one, base = np.eye(4), rest()
    return Body(one, one, one, one, one, base.arms, base.legs, fist=True)


def _aim_pole(arm, ik, upper: str, lower: str) -> None:
    """Blender's pole angle is the turn between the first bone's X axis and the pole. It is measured here: solve the rest
    pose with none, see how far round the limb the middle joint is off, and turn it back."""
    want = arm.data.bones[lower].head_local
    root, end = arm.data.bones[upper].head_local, arm.data.bones[lower].tail_local
    along = (end - root).normalized()

    def off(angle: float) -> float:
        ik.pole_angle = angle
        bpy.context.view_layer.update()
        a, b = (p - root - along * (p - root).dot(along) for p in (arm.pose.bones[lower].head, want))
        return math.atan2(a.cross(b).dot(along), a.dot(b))

    turned = off(0.0)
    ik.pole_angle = min((turned, -turned), key=lambda t: abs(off(t)))


def _constrain(arm) -> None:
    bones = arm.pose.bones
    for _, tag in SIDES:
        for lower, upper, end, pole, ctrl in (
                (f"forearm_{tag}", f"upper_arm_{tag}", f"hand_{tag}", f"pole_elbow_{tag}", f"ctrl_hand_{tag}"),
                (f"shin_{tag}", f"thigh_{tag}", f"foot_{tag}", f"pole_knee_{tag}", f"ctrl_foot_{tag}")):
            ik = bones[lower].constraints.new("IK")
            ik.target = ik.pole_target = arm
            ik.subtarget, ik.pole_subtarget = ctrl, pole
            bones[lower].lock_ik_y = bones[lower].lock_ik_z = True
            ik.chain_count, ik.iterations, ik.use_stretch = 2, 500, False
            follow = bones[end].constraints.new("COPY_ROTATION")
            follow.target, follow.subtarget = arm, ctrl
            follow.target_space = follow.owner_space = "POSE"
    hold = bones["ctrl_hand_L"].constraints.new("CHILD_OF")
    hold.name = "hold_gun"
    hold.target, hold.subtarget = arm, "weapon"
    base = rest()
    # With the controller at rest the left hand sits on the fore grip of a gun that has moved with the weapon bone.
    grip = base.gun @ np.linalg.inv(base.into[1])
    hold.influence = 0.0
    for _, tag in SIDES:
        for upper, lower in ((f"upper_arm_{tag}", f"forearm_{tag}"), (f"thigh_{tag}", f"shin_{tag}")):
            _aim_pole(arm, bones[lower].constraints["IK"], upper, lower)
    hold.inverse_matrix = Matrix(np.linalg.inv(rest_bones()["weapon"][0]) @ grip @ np.linalg.inv(base.arms[1][3]))


# --- posing and baking ---------------------------------------------------------------------------
def solve_live(arm, live: bool) -> None:
    """live: the controllers move the limbs. Otherwise the output bones follow their own keys only."""
    for bone in arm.pose.bones:
        for constraint in bone.constraints:
            constraint.enabled = live


def set_pose(arm, posed: dict) -> None:
    """Puts the output bones where the deltas say, without any constraint."""
    solve_live(arm, False)
    for name, m in basis(posed).items():
        arm.pose.bones[name].matrix_basis = Matrix(m)
    bpy.context.view_layer.update()
