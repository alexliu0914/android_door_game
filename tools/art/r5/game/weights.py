"""Skin weights of the R5 soldier, at most two bones per point, for the high-poly parts and for any low-poly mesh.

  bones, share = weights.at("suit", points)     points: (n, 3) in the rest pose; bones index skeleton.BONES

The uniform is one skin over the whole body. Every limb is a chain of bones and a point has one place u on it:
1.3 means 0.7 of bone 1 and 0.3 of bone 2. So two weights are always enough, and u can be smoothed and
interpolated freely. The places come from the high-poly generator itself: the uniform is posed in the static poses
and through both run cycles, every cage vertex takes the u that follows them best, and neighbours are
evened out. All other cloth pieces read u from the nearest place on the uniform.
"""

from __future__ import annotations

import functools

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc

from bust.rig import solve
from parts5 import poses, suit_cage, suit_folds, suit_pocket, suit_skin

from . import skeleton as sk

LEG = ("hips", "thigh", "shin", "foot")
ARM = ("chest", "upper_arm", "forearm")
STEP = 0.05
EVEN = 4e-3  # pull towards the neighbours, m^2 per u^2
BELT_LOW = 0.334  # above it the uniform follows the trunk only, so no thigh can push cloth through the belt
RIGID = {"head": "head", "belt": "hips", "pack": "pack", "gun": "weapon", "collar": "chest", "neck": "head",
         "palm": "palm_L", "fist": "fist_L"}


def smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def tagged(bone: str, side: int) -> str:
    return bone if bone in sk.INDEX else f"{bone}_{'L' if side > 0 else 'R'}"


# --- the uniform, posed without Blender ----------------------------------------------------------
class Uniform:
    """The rest cage and its chain places, fitted to the high-poly generator."""

    def __init__(self) -> None:
        self.cage = suit_cage.build()
        self.skin = suit_skin.Skin(self.cage)
        self.normal = suit_cage.normals(self.cage.co, self.cage.faces)
        self.rest = self.posed(solve(poses.A_POSE))
        self.leg, self.arm = np.zeros(len(self.rest)), np.zeros(len(self.rest))
        self._train()
        self.tree = BVHTree.FromPolygons([Vector(p) for p in self.rest], self.cage.faces.tolist())

    def posed(self, rig) -> np.ndarray:
        """The cage as parts5/suit.py shapes it, in the world."""
        skin, cage = self.skin, self.cage
        bends = skin.bends(rig)
        rest = cage.co + self.normal * suit_folds.displacement(cage, self.normal, skin.flex(bends))[:, None]
        co = skin.hem(rest, skin.pose(rest, bends), bends)
        for side in (1, -1):
            box = suit_pocket.Box(side, bends[side][1])
            box.settle(co, skin.limb[side])
            co = box.press(co, skin.limb[side], skin.fill[side])
        m = np.array(rig.torso)
        return co @ m[:3, :3].T + m[:3, 3]

    def _train(self) -> None:
        shots = [(solve(p), 2.0) for name, p in poses.POSES.items() if name not in ("a_pose", "run")]
        shots += [(solve(poses.run_cycle(k / 8, mode)), 1.0) for mode in ("hold", "shoot") for k in (1, 2, 3, 5, 6, 7)]
        self.shots = [(sk.deltas(sk.from_rig(rig)), self.posed(rig), weight) for rig, weight in shots]
        x, z = self.rest[:, 0], self.rest[:, 2]
        sleeves = np.concatenate([np.concatenate(self.cage.arm[s][1:]) for s in (1, -1)])
        torso = np.ones(len(x), bool)
        torso[sleeves] = False
        for side in (1, -1):
            legs = np.where(torso & (z < BELT_LOW) & (x * side >= -1e-6))[0]
            u = self._fit(LEG, side, legs)
            # The middle of the crotch belongs to both legs, so to neither; the waist belongs to the belt.
            calm = smooth(np.abs(x[legs]) / 0.022) * smooth((BELT_LOW - z[legs]) / 0.030)
            self.leg[legs] = np.where(u < 1.0, u * np.where(z[legs] > 0.255, calm, np.maximum(calm, u)), u)
            ring = np.concatenate(self.cage.arm[side][1:])
            near = np.where(torso & (x * side > 0.060) & (z > 0.41))[0]
            both = np.concatenate([ring, near])
            u = self._fit(ARM, side, both)
            reach = np.r_[np.ones(len(ring)), smooth((x[near] * side - 0.060) / 0.030) * smooth((z[near] - 0.41) / 0.02)]
            self.arm[both] = u * reach

    def _fit(self, chain: tuple, side: int, pick: np.ndarray) -> np.ndarray:
        places = np.arange(0.0, len(chain) - 1 + 1e-6, STEP)
        cost = np.zeros((len(pick), len(places)))
        rest = np.c_[self.rest[pick], np.ones(len(pick))]
        for posed, target, weight in self.shots:
            m = [posed[tagged(b, side)] for b in chain]
            moved = [rest @ b[:3].T for b in m]
            for k, u in enumerate(places):
                i = min(int(u + 1e-9), len(chain) - 2)
                q = moved[i] * (1 - u + i) + moved[i + 1] * (u - i)
                cost[:, k] += weight * ((q - target[pick]) ** 2).sum(1)
        cost /= sum(s[2] for s in self.shots)
        where = -np.ones(len(self.rest), int)
        where[pick] = np.arange(len(pick))
        edge = where[self.cage.edge]
        edge = edge[(edge >= 0).all(1)]
        degree = np.maximum(np.bincount(edge.ravel(), minlength=len(pick)), 1)
        u = places[cost.argmin(1)]
        for _ in range(60):
            total = np.zeros(len(pick))
            np.add.at(total, edge[:, 0], u[edge[:, 1]])
            np.add.at(total, edge[:, 1], u[edge[:, 0]])
            u = 0.5 * u + 0.5 * places[(cost + EVEN * (places[None] - (total / degree)[:, None]) ** 2).argmin(1)]
        return u

    def places(self, points) -> tuple[np.ndarray, np.ndarray]:
        """Leg and arm place of each point, read from the nearest spot on the uniform."""
        faces, leg, arm = self.cage.faces, np.empty(len(points)), np.empty(len(points))
        for k, p in enumerate(np.asarray(points, float)):
            spot, _, face, _ = self.tree.find_nearest(Vector(p))
            ids = faces[face]
            w = np.array(poly_3d_calc([Vector(self.rest[i]) for i in ids], spot))
            leg[k], arm[k] = w @ self.leg[ids], w @ self.arm[ids]
        return leg, arm


@functools.lru_cache(maxsize=1)
def uniform() -> Uniform:
    return Uniform()


# --- weights by part -----------------------------------------------------------------------------
def _empty(n: int) -> tuple[np.ndarray, np.ndarray]:
    return np.zeros((n, 2), int), np.tile([1.0, 0.0], (n, 1))


def _pair(n: int, first: str, second: str, share) -> tuple[np.ndarray, np.ndarray]:
    bones, weight = _empty(n)
    bones[:] = sk.INDEX[first], sk.INDEX[second]
    share = np.broadcast_to(np.asarray(share, float), (n,))
    weight[:, 0], weight[:, 1] = 1.0 - share, share
    return bones, weight


def _chain(bones, weight, pick, chain, side: int, u) -> None:
    index = np.array([sk.INDEX[tagged(b, side)] for b in chain])
    i = np.minimum(u[pick].astype(int), len(chain) - 2)
    bones[pick, 0], bones[pick, 1] = index[i], index[i + 1]
    weight[pick, 1] = u[pick] - i
    weight[pick, 0] = 1.0 - weight[pick, 1]


def _trunk(z) -> tuple[np.ndarray, np.ndarray]:
    """Hips below the belt's upper edge, chest from the ribs up. The waist is only a few centimetres long."""
    z = np.asarray(z, float)
    bones, weight = _empty(len(z))
    low = z < 0.408
    bones[low] = sk.INDEX["hips"], sk.INDEX["spine"]
    bones[~low] = sk.INDEX["spine"], sk.INDEX["chest"]
    weight[:, 1] = np.where(low, smooth((z - 0.380) / 0.028), smooth((z - 0.408) / 0.028))
    weight[:, 0] = 1.0 - weight[:, 1]
    return bones, weight


def _suit(points) -> tuple[np.ndarray, np.ndarray]:
    leg, arm = uniform().places(points)
    bones, weight = _trunk(points[:, 2])
    for side in (1, -1):
        mine = points[:, 0] * side >= 0.0
        _chain(bones, weight, mine & (leg > 0.0) & (points[:, 2] < 0.36), LEG, side, leg)
        _chain(bones, weight, mine & (arm > 0.02), ARM, side, arm)
    return bones, weight


def _cape(points) -> tuple[np.ndarray, np.ndarray]:
    """The front lobes ride a little on the upper arms, the back flap hangs on cape_back, the rest is chest.

    The left lobe lies on the arm that reaches for the fore grip and is lifted far more than the right one."""
    x, y, z = points.T
    angle, reach = np.degrees(np.arctan2(np.abs(x), -y)), np.hypot(x, y)
    lobe = np.exp(-(((angle - 43.0) / 17.0) ** 2)) * smooth((reach - 0.082) / 0.050)
    share = np.where(x > 0.0, 0.36, 0.10) * lobe + 0.05 * smooth((angle - 60.0) / 15.0) * smooth((130.0 - angle) / 20.0)
    bones, weight = _empty(len(points))
    bones[:, 0], bones[:, 1] = sk.INDEX["chest"], sk.INDEX["cape_back"]
    weight[:, 1] = smooth((angle - 112.0) / 40.0) * smooth((0.530 - z) / 0.055)
    for side in (1, -1):
        arm = (angle < 112.0) & (x * side >= 0.0)
        bones[arm, 1], weight[arm, 1] = sk.INDEX[tagged("upper_arm", side)], (share * smooth((112.0 - angle) / 14.0))[arm]
    weight[:, 0] = 1.0 - weight[:, 1]
    return bones, weight


def at(part: str, points) -> tuple[np.ndarray, np.ndarray]:
    """part: suit, cape, straps, collar, belt, pack, head, neck, gun, boot_L/R, cuff_L/R (trousers), bag_L/R (above them),
    pocket_L/R, glove_R, glovecuff_L/R, wrist_L/R, palm or fist (the two left gloves)."""
    points = np.asarray(points, float).reshape(-1, 3)
    n, (name, _, tag) = len(points), part.partition("_")
    if name in RIGID:
        return _pair(n, RIGID[name], RIGID[name], 0.0)
    if name == "suit":
        return _suit(points)
    if name == "pocket":  # one stiff box with its flap: the cloth's own weights tore it open under the belt when the knee rose
        bones, weight = _suit((suit_pocket.CENTRE * [1.0 if tag == "L" else -1.0, 1.0, 1.0])[None])
        return bones.repeat(n, 0), weight.repeat(n, 0)
    if name == "straps":
        return _trunk(points[:, 2])
    if name == "cape":
        return _cape(points)
    if name == "wrist":  # the low-poly sleeve in front of the glove's cuff, for the same reason as the trousers' bag below
        return _pair(n, f"hand_{tag}", f"forearm_{tag}", 0.60)
    if name in ("glove", "glovecuff"):
        return _pair(n, f"hand_{tag}", f"forearm_{tag}", 0.0)
    if name == "boot":  # the shaft gives a little towards the shin; the toe cap, as high as the ankle, does not
        toe = 0.017 * np.clip((-points[:, 1] + 0.004) / 0.035, 0.0, 1.0)
        return _pair(n, f"foot_{tag}", f"shin_{tag}", 0.20 * smooth((points[:, 2] - 0.080 - toe) / 0.050))
    if name in ("cuff", "bag"):  # the low-poly trousers' bag over the cuff: free to swing, but it never saws through the cuff
        return _pair(n, f"foot_{tag}", f"shin_{tag}", {"cuff": 0.20, "bag": 0.60}[name])
    raise ValueError(f"no weights for part {part}")


def part_of(name: str) -> str:
    """The part whose weights a high-poly object takes, from its name in r5_main.build."""
    tag = "L" if "_L" in name else "R"
    table = (("R5_Gun", "gun"), ("R5_Palm", "palm"), ("R5_Fist", "fist"), ("R5_GloveCuff", f"glovecuff_{tag}"),
             ("R5_Hand", f"glove_{tag}"), ("R5_TrouserCuff", f"cuff_{tag}"), ("R5_CuffPlug", f"cuff_{tag}"),
             ("R5_Collar", "collar"), ("R5_Clasp", "collar"), ("R5_Cape", "cape"), ("R5_Pack", "pack"),
             ("R5_BeltLoops", "belt"), ("R5_Belt", "belt"), ("R5_Chest", "straps"), ("R5_Suit", "suit"), ("R5_Pocket", f"pocket_{tag}"),
             ("R5_Boot", f"boot_{tag}"), ("R5_Sole", f"boot_{tag}"), ("R5_Tread", f"boot_{tag}"), ("R5_Neck", "neck"))
    return next((part for start, part in table if name.startswith(start)), "head")


def on_pocket(points: np.ndarray) -> np.ndarray:
    """Which points of the uniform's stitches belong to a thigh pocket: they stand off the cloth there."""
    out = np.zeros(len(points), bool)
    near = np.linalg.norm(points * np.sign(points[:, :1]) ** [1, 0, 0] - suit_pocket.CENTRE, axis=1) < 0.075
    for i in np.where(near)[0]:
        out[i] = uniform().tree.find_nearest(Vector(points[i]))[3] > 0.004
    return out


def skin(points: np.ndarray, bones: np.ndarray, weight: np.ndarray, posed: dict) -> np.ndarray:
    """Linear blend skinning with numpy, as the game's shader does it."""
    m = np.array([posed[b] for b in sk.BONES])[:, :3]
    p = np.c_[points, np.ones(len(points))]
    out = np.zeros((len(points), 3))
    for k in range(2):
        out += np.einsum("nij,nj->ni", m[bones[:, k]], p) * weight[:, k : k + 1]
    return out


# --- the high-poly soldier in the bind pose ----------------------------------------------------------
def bind_soldier(mats: dict) -> list:
    """The high-poly soldier as the armature binds it: the A-pose, but the gloves already hold their shapes (the left
    one twice), the gun lies in the right hand and the chest buckles sit where they are in the hold pose."""
    import r5_main

    from parts5 import gun, hands, pack

    base, rest_rig = sk.rest(), solve(poses.A_POSE)
    made = r5_main.build(poses.A_POSE, mats, ["suit", "boots", "cape", "head"], True)

    def glove(source, side: int, name: str) -> None:
        # The generator only looks at the hand's own frame and the gun's place in it.
        rig = solve(source)
        rig.arms[side] = rest_rig.arms[side]
        if side in rig.grips:
            rig.gun = Matrix(base.arms[side][3] @ np.array(rig.grips[side].into))
        for obj in hands.build(mats, rig):
            tag = "_L" if side > 0 else "_R"
            if not obj.name.split(".")[0].endswith(tag) or (name == "R5_Fist_L" and "Cuff" in obj.name):
                bpy.data.objects.remove(obj, do_unlink=True)
                continue
            if "Cuff" not in obj.name:
                obj.name = name
            obj["part"] = "hands"
            made.append(obj)

    glove(poses.SHOOT, 1, "R5_Palm_L")
    glove(poses.SHOOT, -1, "R5_Hand_R")
    glove(poses.RUN_HOLD, 1, "R5_Fist_L")
    # The straps are laid on the uniform that stands in the scene, so the hold pose is brought to it.
    hold = solve(poses.HOLD)
    back = hold.torso.inverted()
    hold.arms = {side: (*(back @ p for p in row[:3]), back @ row[3]) for side, row in hold.arms.items()}
    hold.torso = Matrix()
    kit = pack.build(mats, hold)
    for obj in kit:
        obj["part"] = "pack"
    rest_rig.gun = Matrix(base.gun)
    weapon = gun.build(mats, rest_rig)
    for obj in weapon:
        obj["part"] = "gun"
    bpy.context.view_layer.update()
    return made + kit + weapon


def bind(obj, arm) -> None:
    """Vertex groups on the object's own cage and an armature modifier in front of its subdivision."""
    m = np.array(obj.matrix_world)
    co = np.empty(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
    bones, weight = at(part_of(obj.name), co)
    if obj.name.startswith("R5_SuitStitches"):
        for tag, side in (("L", co[:, 0] > 0.0), ("R", co[:, 0] < 0.0)):
            pick = on_pocket(co) & side
            bones[pick], weight[pick] = at(f"pocket_{tag}", co[pick])
    obj.vertex_groups.clear()
    for index in np.unique(bones[weight > 0.0]):
        group = obj.vertex_groups.new(name=sk.BONES[index])
        share = (weight * (bones == index)).sum(1)
        for value in np.unique(np.round(share[share > 0.0], 3)):
            group.add(np.where(np.abs(share - value) < 5e-4)[0].tolist(), float(value), "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object, mod.use_vertex_groups = arm, True
    obj.modifiers.move(len(obj.modifiers) - 1, 0)
