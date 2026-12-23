"""Bends the rest cage into a pose.

Each joint turns its limb by an angle that grows smoothly over several rings, so a section keeps
its size through the bend. On the inside of a bend the two halves meet at the bisecting plane
instead of passing through each other, which leaves a soft crease as cloth does.
"""

from __future__ import annotations

import math

import numpy as np

from bust.rig import Pose, Rig, solve

from . import boots, hands
from .suit_cage import ARM_RINGS, ARM_SPAN, LEG_PACE, PATCH, PATCH_ROW, Cage, arm_axes, laplacian, normals, smooth

# The sleeve's end lies in the glove's cuff: height in the cuff's frame and the cloth's radius there. It touches
# the mouth all round and stays under the two rolls.
SLEEVE_H = (-0.0480, -0.0390, -0.0300, -0.0200, -0.0100)
SLEEVE_R = (0.0384, 0.0372, 0.0360, 0.0330, 0.0290)
KNEE = (0.0740, -0.0040)  # middle of the trouser leg at the knee


def _v(p) -> np.ndarray:
    return np.array([p[0], p[1], p[2]], float)


def _unit(v):
    return v / max(np.linalg.norm(v), 1e-12)


def arc(a, b) -> tuple[np.ndarray, float]:
    """Axis and angle of the shortest turn from a to b."""
    a, b = _unit(a), _unit(b)
    axis = np.cross(a, b)
    s = np.linalg.norm(axis)
    return (axis / s if s > 1e-9 else np.array([1.0, 0, 0])), math.atan2(s, float(a @ b))


def turn(p, pivot, axis, angle) -> np.ndarray:
    """Rodrigues rotation of points about pivot, each by its own angle."""
    q = p - pivot
    angle = np.broadcast_to(np.asarray(angle, float), (len(q),))
    c, s = np.cos(angle)[:, None], np.sin(angle)[:, None]
    return pivot + q * c + np.cross(np.broadcast_to(axis, q.shape), q) * s + axis * (q @ axis)[:, None] * (1 - c)


def _rest(side: int):
    rig = solve(Pose())
    return [_v(p) for p in rig.arms[side][:3]], [_v(p) for p in rig.legs[side][:3]]


def _posed(rig: Rig, side: int):
    inverse = rig.torso.inverted()
    return [_v(inverse @ p) for p in rig.arms[side][:3]], [_v(inverse @ p) for p in rig.legs[side][:3]]


class Bend:
    """One limb: how its two joints turn from the rest pose, in the torso frame."""

    def __init__(self, rest, posed, crease: float = 0.0, dome: tuple | None = None) -> None:
        self.dome = dome  # (centre, half width, radius) of the round cap over the outside of a closed joint
        self.crease = crease  # how deep the crease of a closed joint lies from the bone, 0 for no limit
        self.rest, self.posed = rest, posed
        self.axis1, self.angle1 = arc(rest[1] - rest[0], posed[1] - posed[0])
        back = turn((posed[2] - posed[1])[None], np.zeros(3), self.axis1, -self.angle1)[0]
        self.axis2, self.angle2 = arc(rest[2] - rest[1], back)
        self.lower = _unit(back)
        self.upper = _unit(rest[1] - rest[0])
        self.first = _unit(posed[1] - posed[0])
        self.shift = posed[0] - rest[0]
        # How far the first bone swings forward, signed, radians.
        self.lift = math.atan2(-self.first[1], -self.first[2]) - math.atan2(-self.upper[1], -self.upper[2])
        # The bend beyond the rest pose, signed: positive when the joint closes further.
        now = arc(self.upper, self.lower)[1]
        self.flex = (now - arc(self.upper, rest[2] - rest[1])[1]) / (math.pi / 2)
        self.close = smooth(np.array((now - 0.45) / 0.6))

    def apply(self, co, w0, w1, w2, along):
        """w0 follows the shifted joint, w1 the first bone, w2 the second; along is the distance
        past the second joint."""
        p = turn(co, self.rest[1], self.axis2, self.angle2 * w2)
        n = _unit(self.upper + self.lower)
        g = (p - self.rest[1]) @ n
        least = 0.35 * np.abs(along)
        over = np.sign(along) * g
        soft = 0.5 * (over + least + np.sqrt((over - least) ** 2 + 0.005**2))
        near = np.exp(-((along / 0.06) ** 2))
        p = p + n * ((np.sign(along) * soft - g) * near * float(self.close) * (np.abs(along) > 1e-5))[:, None]
        if self.crease and self.flex > 0.0:
            # A closed joint folds in a rounded valley; without this its cloth would stand out as a fin.
            inside = _unit(self.lower - self.upper)
            q = p - self.rest[1]
            g, deep = np.abs(q @ n), q @ inside
            over = deep - (self.crease + 1.15 * g)
            over = 0.5 * (over + np.sqrt(over**2 + 0.006**2))
            p = p - inside * (over * near**2 * w1 * float(self.close) * min(self.flex * 1.4, 1.0))[:, None]
        if self.dome and self.flex > 0.0:
            p = self._cap(p, along)
        p = turn(p, self.rest[0], self.axis1, self.angle1 * w1)
        return p + self.shift * w0[:, None]

    def _cap(self, p, along):
        """Rounds the outside of the closed joint into a dome: two straight tubes would meet there in a box corner."""
        centre, half, radius = self.dome
        outside = _unit(self.upper - self.lower)
        hinge = _unit(np.cross(self.upper, self.lower))
        q = p - centre
        reach = np.maximum(np.linalg.norm(q, axis=1), 1e-6)
        x = np.abs(q @ hinge)
        f = ((x / half) ** 2.3 + (np.sqrt(np.maximum(reach**2 - x**2, 0.0)) / radius) ** 2.3) ** (1 / 2.3)
        capped = 0.5 * (f + 1.0 - np.sqrt((f - 1.0) ** 2 + 0.10**2)) + 0.05
        facing = smooth((q @ outside / reach + 0.05) / 0.55)
        fade = smooth((0.052 - along) / 0.030) * smooth((along + 0.078) / 0.036)
        strength = facing * fade * float(self.close) * min(self.flex * 1.6, 1.0)
        return centre + q * (1.0 - strength * np.clip(1.0 - capped / f, 0.0, 0.6))[:, None]


class Skin:
    def __init__(self, cage: Cage) -> None:
        self.cage = cage
        self.joint: dict = {}  # name -> weights, also written as vertex groups
        co = cage.co
        count = len(co)
        self.melt = np.zeros(count)
        self.fill: dict = {}  # the same, up to the belt: where cloth may rise to meet a pocket
        self.limb: dict = {}  # side -> 1 on its leg and its half of the hips
        for side in (1, -1):
            arm, leg = _rest(side)
            self.joint[f"thigh{side}"], self.joint[f"shin{side}"] = np.zeros(count), np.zeros(count)
            self.joint[f"upper_arm{side}"], self.joint[f"forearm{side}"] = np.zeros(count), np.zeros(count)
            self._leg(side, leg, co)
            self._arm(side, arm, co)
            self.limb[side] = (co[:, 0] * side > 0.02) * (co[:, 2] < 0.345) * (self.joint[f"upper_arm{side}"] == 0.0)
            # The cloth near the hem belongs to the boot's cuff, which must stay filled.
            self.limb[side] = self.limb[side] * smooth((co[:, 2] - 0.176) / 0.024)
            self.fill[side] = self.limb[side]
            # Next to the belt it stays with the belt: a pocket pressed in there would open a gap under it.
            self.limb[side] = self.limb[side] * smooth((0.324 - co[:, 2]) / 0.026)

    def _leg(self, side, joints, co) -> None:
        w1, w2 = self.joint[f"thigh{side}"], self.joint[f"shin{side}"]
        lateral = smooth((co[:, 0] * side - 0.004) / 0.050)
        for (r, _), v in self.cage.torso.items():
            if r < 7:
                w1[v] = 0.22 * float(smooth(np.array(1.0 - r / 7.0))) * lateral[v]
        for j, ring in enumerate(self.cage.leg[side]):
            if j:
                w = 0.22 + 0.78 * float(smooth(np.array(j * LEG_PACE / 9.0)))
                inner = lateral[ring] + (1 - lateral[ring]) * float(smooth(np.array(j * LEG_PACE / 6.0)))
                w1[ring] = w * inner
                self.melt[ring] = max(1.0 - j * LEG_PACE / 9.0, 0.0)
        t = (co - joints[1]) @ _unit(_unit(joints[2] - joints[1]) + _unit(joints[1] - joints[0]))
        self.shin_t = getattr(self, "shin_t", {})
        self.shin_t[side] = t
        rows = np.concatenate([np.array(r) for r in self.cage.leg[side][1:]])
        w2[rows] = smooth((t[rows] + 0.030) / 0.062)

    def _arm(self, side, joints, co) -> None:
        w1, w2 = self.joint[f"upper_arm{side}"], self.joint[f"forearm{side}"]
        mid = 12 if side > 0 else 36
        for (r, i), v in self.cage.torso.items():
            d = max(abs(i - mid) - PATCH // 2, abs(r - PATCH_ROW - PATCH // 2) - PATCH // 2)
            if d < 4:
                w1[v] = 0.18 * float(smooth(np.array(1.0 - d / 4.0)))
        for j, ring in enumerate(self.cage.arm[side]):
            if j:
                w1[ring] = 0.18 + 0.82 * float(smooth(np.array(j / 8.0)))
                self.melt[ring] = max(1.0 - j / 8.0, 0.0)
        axis = arm_axes()[0] * [side, 1, 1]
        t = (co - joints[1]) @ _unit(axis)
        self.arm_t = getattr(self, "arm_t", {})
        self.arm_t[side] = t
        rows = np.concatenate([np.array(r) for r in self.cage.arm[side][1:]])
        w2[rows] = smooth((t[rows] + 0.030) / 0.060)

    def bends(self, rig: Rig) -> dict:
        out = {}
        for side in (1, -1):
            rest_arm, rest_leg = _rest(side)
            arm, leg = _posed(rig, side)
            out[side] = (Bend(rest_arm, arm, 0.022), Bend(rest_leg, leg, 0.034, (np.array([KNEE[0] * side, KNEE[1], rest_leg[1][2]]), 0.0660, 0.0740)))
            out[side][0].cuff = np.array(rig.torso.inverted() @ hands.cuff_frame(rig, side))
            # Where the boot's cuff has gone since the rest pose, in the torso frame.
            rest = np.array(boots.cuff_frame(solve(Pose()), side))
            out[side][1].cuff = (rest, np.array(rig.torso.inverted()) @ np.array(boots.cuff_frame(rig, side)))
        return out

    def flex(self, bends: dict) -> dict:
        """Per side: hip, knee and elbow flex and the angle round the sleeve of the elbow's inside."""
        out = {}
        axis, up, front = arm_axes()
        for side in (1, -1):
            arm, leg = bends[side]
            pull = _unit(arm.lower - arm.upper * (arm.lower @ arm.upper)) * [side, 1, 1]
            inner = math.degrees(math.atan2(pull @ front, pull @ up))
            out[side] = (leg.angle1 / (math.pi / 2), max(leg.flex, 0.0), max(arm.flex, 0.0), inner)
        return out

    def _lap(self, side: int, leg: Bend, out: np.ndarray) -> np.ndarray:
        """A thigh swung forward would leave the belly as a shelf with a square edge; the cloth there runs in one
        round pull from the belly over the thigh to the knee."""
        lift = float(smooth(np.array((leg.lift - math.radians(8.0)) / math.radians(34.0))))
        if lift <= 0.0:
            return out
        x, y, z = (self.cage.co * [side, 1, 1]).T
        weight = smooth((z - 0.200) / 0.024) * smooth((0.300 - z) / 0.026) * smooth((0.018 - y) / 0.055) * smooth((x - 0.004) / 0.022)
        return laplacian(out, self.cage.edge, weight * lift * (self.joint[f"upper_arm{side}"] == 0.0), 20)

    def hem(self, rest: np.ndarray, out: np.ndarray, bends: dict) -> np.ndarray:
        """The end of the trouser leg sits in the boot's cuff in every pose, and the cloth above lies on the cuff's rim.
        rest: the rest cage with its folds; out: the posed one."""
        out = out.copy()
        for side in (1, -1):
            low = np.concatenate([np.array(r) for r in self.cage.leg[side][1:]])
            low = low[self.cage.co[low][:, 2] < 0.215]
            a, b = bends[side][1].cuff
            z = self.cage.co[low][:, 2]
            into_a, into_b = (rest[low] - a[:3, 3]) @ a[:3, :3], (out[low] - b[:3, 3]) @ b[:3, :3]
            # The leg stands straight over the hip, the ankle a little further back: the last stretch closes that gap.
            back = 0.0085 * smooth((0.215 - z) / 0.040)
            into_a[:, 1] += back
            into_b[:, 1] += back
            turned = float(np.clip(np.linalg.norm(b[:3, :3] - a[:3, :3]) * 4.0, 0.0, 1.0))
            # In the ring the cloth fills it to the middle of its wall all round; above the rim it blouses, below the knee it is tucked.
            y = into_a[:, 1] + 0.001
            r = np.hypot(into_a[:, 0] / boots.CUFF_X, y / boots.CUFF_Y)
            fill = 0.80 + 0.15 * smooth((z - 0.154) / 0.011) - 0.10 * smooth((z - 0.1660) / 0.0085)
            into_a[:, 0] *= fill / r
            into_a[:, 1] = y * fill / r - 0.001
            own = smooth((0.189 - z) / 0.018)[:, None]
            q = into_b * (1 - own) + into_a * own
            # Cloth that the bend would push down into the ring is held up by its rim and swells outwards instead.
            floor = boots.CUFF_HIGH + 0.22 * (z - 0.163)
            short = np.where(z > 0.163, floor - q[:, 2], -1.0)
            short = 0.5 * (short + np.sqrt(short**2 + 0.006**2)) * smooth((z - 0.163) / 0.006) * smooth((0.213 - z) / 0.012) * turned
            q[:, 2] += short
            r = np.hypot(q[:, 0] / boots.CUFF_X, q[:, 1] / boots.CUFF_Y)
            swell = np.minimum(5.0 * short, np.maximum(1.12 - r, 0.0) * 0.6)
            q[:, :2] *= (1.0 + swell / np.maximum(r, 1e-6))[:, None]
            out[low] = q @ b[:3, :3].T + b[:3, 3]
            if turned > 0.0:
                # Between rim and knee the cloth now has less room than the bend gave it: it is evened out into one round bulge.
                mine = np.zeros(len(out))
                mine[low] = 0.9 * smooth((z - 0.167) / 0.008) * turned * max(float(smooth(np.array(bends[side][1].flex / 0.45))), 0.90)
                near = np.concatenate([np.array(r) for r in self.cage.leg[side][1:]])
                near = near[self.cage.co[near][:, 2] >= 0.215]
                mine[near] = mine[low].max() * smooth((0.243 - self.cage.co[near][:, 2]) / 0.026)
                out = laplacian(out, self.cage.edge, mine, 18)
                # Evening out costs volume; the knee gets it back as a soft swelling.
                x, y, z = self.cage.co.T
                ahead = smooth((0.030 - y) / 0.060) * smooth((z - 0.170) / 0.022) * smooth((0.240 - z) / 0.026) * (x * side > 0.0)
                raised = float(smooth(np.array(bends[side][1].lift / math.radians(55.0)))) * turned
                swell = 0.0080 * max(float(mine.max()), raised) * ahead * (self.joint[f"thigh{side}"] > 0.5)
                out = out + normals(out, self.cage.faces) * swell[:, None]
        return out

    def _tuck(self, side: int, arm: Bend, out: np.ndarray) -> np.ndarray:
        """Centres the end of the sleeve in the glove's cuff, whose axis leans with the wrist and not with the sleeve."""
        rings = self.cage.arm[side][1:]
        t = np.repeat([0.004 + ARM_SPAN * j / ARM_RINGS for j in range(1, len(rings) + 1)], len(rings[0]))
        ring, m = np.concatenate([np.array(r) for r in rings]), arm.cuff
        q = (out[ring] - m[:3, 3]) @ m[:3, :3]
        radius = np.maximum(np.hypot(q[:, 0] / hands.CUFF_FLAT, q[:, 1]), 1e-6)
        own = smooth((t - 0.102) / 0.015)
        q[:, :2] *= (1.0 + own * (np.interp(q[:, 2], SLEEVE_H, SLEEVE_R) / radius - 1.0))[:, None]
        out = out.copy()
        out[ring] = q @ m[:3, :3].T + m[:3, 3]
        return out

    def pose(self, co: np.ndarray, bends: dict) -> np.ndarray:
        """co: the rest cage with its folds. Returns the posed cage in the torso frame."""
        out = co.copy()
        for side in (1, -1):
            arm, leg = bends[side]
            for bend, names, t, rings in ((arm, (f"upper_arm{side}", f"forearm{side}"), self.arm_t[side], self.cage.arm[side]),
                                          (leg, (f"thigh{side}", f"shin{side}"), self.shin_t[side], self.cage.leg[side])):
                w1, w2 = self.joint[names[0]], self.joint[names[1]]
                pick = np.unique(np.concatenate([np.where(w1 > 0)[0], np.concatenate([np.array(r) for r in rings[1:]])]))
                out[pick] = bend.apply(co[pick], w1[pick], w1[pick], w2[pick], t[pick])
        moved = max(max(b.angle1 for b in bends[s]) for s in (1, -1))
        if moved > 1e-4:
            # The bends are ironed a little, so a tight joint creases softly instead of puckering.
            soft = self.melt * min(moved, 1.0)
            for side in (1, -1):
                for bend, t, name in ((bends[side][0], self.arm_t[side], "upper_arm"), (bends[side][1], self.shin_t[side], "thigh")):
                    near = np.exp(-((t / (0.022 if name == "upper_arm" else 0.032)) ** 2)) * float(bend.close) * min(max(bend.flex, 0.0) * 1.5, 1.0)
                    soft = np.maximum(soft, 0.8 * near * (self.joint[f"{name}{side}"] > 0.5))
            out = laplacian(out, self.cage.edge, soft, 14)
        for side in (1, -1):
            out = self._lap(side, bends[side][1], self._tuck(side, bends[side][0], out))
        # Two thick legs that pass each other press flat against the middle plane.
        for side in (1, -1):
            for j, ring in enumerate(self.cage.leg[side][1:], 1):
                x = out[ring, 0] * side
                gap = 0.0022 * min(j * LEG_PACE / 4.0, 1.0)
                out[ring, 0] = side * 0.5 * (x + gap + np.sqrt((x - gap) ** 2 + 0.003**2))
        return out
