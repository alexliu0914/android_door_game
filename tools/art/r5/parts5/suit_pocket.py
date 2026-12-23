"""The thigh pockets. Each is one stiff box: it is cut on the rest thigh and carried by the thigh bone,
so it can never crumple. The cloth gives way to the box, not the other way round.

When the hip closes the box slides a little down the thigh and round to its outer side, clear of the belt.
"""

from __future__ import annotations

import math

import bmesh
import numpy as np
from mathutils import Vector

from bust import geo

from .suit_bind import resample
from .suit_cage import smooth
from .suit_skin import Bend, turn

FACING = math.radians(49.0)  # from straight ahead towards the outer side
CENTRE = np.array([0.1220, -0.0470, 0.2490])
LEAN = np.array([-0.085, 0.040, 1.0])  # the box's up direction
BEND = 0.064  # radius the box is curved to, as the thigh is
SLIDE = 0.005  # down the thigh at a fully closed hip
SWING = math.radians(58.0)  # round the thigh at a fully closed hip
DROP = 0.004  # straight down, clear of the belt
STEEP_SLIDE, STEEP_DROP = 0.017, 0.014  # what a knee drawn right up adds to both
HANG = math.radians(42.0)  # how far it then hangs back towards upright, in its own plane
TRAIL = 0.35
PROUD = 0.0008  # it stands off the thigh a little, as in the turnaround, where its side shows from behind
WIDE, TALL = 1.17, 1.04
SHORT = 0.15  # the share of its height it loses at a fully closed hip, so cloth still shows below it
SINK, RISE = 0.024, 0.004  # how far its back may give way to follow a thigh that curves away, or towards it
DEEP = 0.0065  # side wall of the box between the cloth and its padded parts
STITCH = 0.00062
SUNK = -0.0002  # the middle of a stitch against the cloth: more than half of it is buried
PLEAT = [(-0.0040, -0.0007), (-0.0034, 0.0003), (-0.0024, 0.0005), (-0.0012, 0.0004), (-0.0006, 0.0001), (0.0, -0.0003),
         (0.0006, 0.0001), (0.0012, 0.0004), (0.0024, 0.0005), (0.0034, 0.0003), (0.0040, -0.0007)]
PLEAT_LINE = [(-0.0006, 0.0002), (0.0, 0.0002), (0.0006, 0.0002)]


def _unit(v):
    return v / np.linalg.norm(v)


class Box:
    """The frame of one pocket in a pose. place() maps (across, up, height) on the box to the torso frame."""

    def __init__(self, side: int, leg: Bend) -> None:
        self.side = side
        self.form = np.zeros(5)
        mirror = np.array([side, 1.0, 1.0])
        out = np.array([math.sin(FACING), -math.cos(FACING), 0.0])
        up = _unit(LEAN)
        out = _unit(out - up * out.dot(up))
        along = np.cross(up, out)
        along = along if along[0] > 0 else -along
        frame = np.array([along, up, out]) * mirror
        centre = CENTRE * mirror
        hip, bone = leg.rest[0], _unit(leg.rest[1] - leg.rest[0])
        now = _unit(leg.posed[1] - leg.posed[0])
        lift = math.atan2(-now[1], -now[2]) - math.atan2(-bone[1], -bone[2])
        closed = float(smooth(np.array((lift - math.radians(12.0)) / math.radians(58.0))))
        steep = float(smooth(np.array((lift - math.radians(56.0)) / math.radians(30.0))))  # then the belt is in the way
        self.tall = TALL * (1.0 - SHORT * closed)
        zero = np.zeros(3)
        swing = -SWING * closed * side
        frame = turn(frame, zero, bone, swing)
        centre = turn(centre[None], hip, bone, swing)[0] + bone * (SLIDE * closed + STEEP_SLIDE * steep)
        # Behind the body the cloth trails the bone, and so does the box.
        angle = leg.angle1 * (1.0 - TRAIL * float(smooth(np.array(-lift / math.radians(30.0)))))
        frame = turn(frame, zero, leg.axis1, angle)
        self.along, self.up, self.out = turn(frame, zero, frame[2], HANG * closed * side)
        self.centre = turn(centre[None], hip, leg.axis1, angle)[0] + leg.shift
        self.centre = self.centre - np.array([0.0, 0.0, DROP * closed + STEEP_DROP * steep])

    @staticmethod
    def _terms(u, v):
        u, v = np.clip(np.asarray(u, float) / 0.044, -1.2, 1.2), np.clip(np.asarray(v, float) / 0.044, -1.2, 1.2)
        return np.stack([u * u, u * v, v * v, v**3, u * v * v], -1)

    def _bow(self, u, v):
        """The back of the box follows the thigh as it curves away towards the hip and the knee."""
        x = self._terms(u, v) @ self.form
        return np.where(x < 0.0, SINK * np.tanh(x / SINK), RISE * np.tanh(x / RISE))

    def local(self, co: np.ndarray) -> tuple:
        q = co - self.centre + self.out * BEND
        x, y = q @ self.along, q @ self.out
        v = q @ self.up
        u = np.arctan2(x, y) * BEND
        return u, v, np.hypot(x, y) - BEND - self._bow(u, v)

    def _cover(self, u, v, h, reach: float, edge: float):
        far = np.maximum(np.maximum(np.abs(u) - reach, np.abs(v) - reach), 0.0)
        return smooth(1.0 - far / edge) * (np.abs(h) < 0.065)

    def settle(self, co: np.ndarray, limb: np.ndarray) -> None:
        """Lays the box on the cloth of the pose: a shift along its normal and a slight tilt."""
        for last in (False, True):
            u, v, h = self.local(co)
            weight = self._cover(u, v, h, 0.024, 0.018) * limb
            root = np.sqrt(weight)[:, None]
            plane = np.column_stack([np.ones_like(u), u, v])
            # The small ridge keeps the fit steady when little cloth lies under the box.
            ridge = np.diag([0.0, 0.0004, 0.0004]) * float(weight.sum())
            fit = np.linalg.solve((plane * root).T @ (plane * root) + ridge, (plane * weight[:, None]).T @ h)
            self.centre = self.centre + self.out * (float(np.clip(fit[0], -0.02, 0.02)) + (PROUD if last else 0.0))
            tilt = np.clip(fit[1:], -0.55, 0.55)
            self.out = _unit(self.out - self.along * tilt[0] - self.up * tilt[1])
            self.up = _unit(self.up - self.out * (self.up @ self.out))
            self.along = _unit(self.along - self.out * (self.along @ self.out) - self.up * (self.along @ self.up))

        u, v, h = self.local(co)
        h = h + PROUD
        # Cloth standing over the box is pressed down later; the box only follows what falls away from it.
        weight = self._cover(u, v, h, 0.038, 0.016) * limb * smooth((0.022 - h) / 0.018) * smooth((h + 0.045) / 0.015)
        terms = self._terms(u, v)
        heavy = terms * weight[:, None]
        self.form = np.linalg.solve(heavy.T @ terms + np.eye(5) * 0.05 * (float(weight.sum()) + 1.0) * 0.2, heavy.T @ h)

    def press(self, co: np.ndarray, limb: np.ndarray, fill: np.ndarray) -> np.ndarray:
        """The cloth under the box lies flat against its back; limb limits this to its own leg and hip.
        Where the cloth falls away it rises to the box instead, in a soft slope, so the box never shows an open top."""
        u, v, h = self.local(co)
        push = np.minimum(0.0005 - PROUD - h, 0.0) * self._cover(u, v, h, 0.042, 0.015)
        pull = np.maximum(-0.0045 - h, 0.0) * self._cover(u, v, h, 0.040, 0.026) * fill
        a = u / BEND
        radial = np.outer(np.cos(a), self.out) + np.outer(np.sin(a), self.along)
        return co + radial * (push * limb + pull)[:, None]

    def place(self, u: float, v: float, h: float) -> Vector:
        a = u * WIDE / BEND
        h += float(self._bow(u * WIDE, v * self.tall))
        return Vector(self.centre - self.out * BEND + (self.out * math.cos(a) + self.along * math.sin(a)) * (BEND + h)
                      + self.up * v * self.tall)

    def facing(self, u: float) -> Vector:
        a = u * WIDE / BEND
        return Vector(self.out * math.cos(a) + self.along * math.sin(a))


def outline(hw: float, hh: float, radii, n: int = 6) -> list:
    """Rounded rectangle, counter-clockwise from the lower right. radii: lower and upper corners."""
    low, high = radii
    pts = []
    for cx, cy, r, start in ((1, -1, low, -90.0), (1, 1, high, 0.0), (-1, 1, high, 90.0), (-1, -1, low, 180.0)):
        r = max(r, 1e-4)
        for k in range(n + 1):
            a = math.radians(start + 90.0 * k / n)
            pts.append((cx * (hw - r) + r * math.cos(a), cy * (hh - r) + r * math.sin(a)))
        # Extra points keep the straight sides straight under subdivision.
    out = []
    for a, b in zip(pts, pts[1:] + pts[:1]):
        out.append(a)
        gap = math.dist(a, b)
        if gap > 0.01:
            out += [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for t in (0.06, 0.2, 0.35, 0.5, 0.65, 0.8, 0.94)]
    return out


def cushion(bm, box: Box, centre, hw, hh, radii, base: float, height: float, roll: float, crown: float = 0.0) -> None:
    """A padded panel: rolled edges, flat or slightly domed face."""
    rings = []
    steps = [(0.0, base), (0.0, base + (height - base) * 0.45), (0.0, height - roll)]
    steps += [(roll * (1 - math.cos(a)), height - roll + roll * math.sin(a)) for a in np.radians((30, 60, 90))]
    cu, cv = centre

    def dome(u, v):
        return height + crown * (1.0 - ((u - cu) / hw) ** 2) * (1.0 - ((v - cv) / hh) ** 2)

    for inset, h in steps:
        ring = outline(hw - inset, hh - inset, [max(r - inset, 0.0008) for r in radii])
        rings.append([(cu + u, cv + v, h) for u, v in ring])
    last = rings[-1]
    # Many rings, each laid on the curved box, or the face would show the folds of an envelope.
    for scale in (0.96, 0.89, 0.80, 0.70, 0.59, 0.47, 0.34, 0.21, 0.08):
        pts = [(cu + (u - cu) * scale, cv + (v - cv) * scale) for u, v, _ in last]
        rings.append([(u, v, dome(u, v)) for u, v in pts])
    geo.loft(bm, [[box.place(*p) for p in ring] for ring in rings], end=box.place(cu, cv, height + crown))


def _lower_part(hw: float, hh: float, radii, cv: float, top: float, turn_at: float) -> np.ndarray:
    """The left, lower and right edge of a rounded rectangle, as an evenly spaced open line."""
    pts = [(u, v + cv) for u, v in outline(hw, hh, radii) if v + cv < top]
    pts = sorted(pts, key=lambda p: math.atan2(p[0], turn_at - p[1]))
    return resample([(u, v, 0.0) for u, v in pts], 0.002)


BASE = dict(centre=(0.0, -0.0015), hw=0.0415, hh=0.0410, radii=(0.012, 0.008), base=-0.024, height=0.0062 + DEEP, roll=0.0056)
FRONT = dict(centre=(0.0, -0.0040), hw=0.0360, hh=0.0360, radii=(0.011, 0.006), base=0.0, height=0.0132 + DEEP, roll=0.0056, crown=0.0022)
FLAP = dict(centre=(0.0, 0.0268), hw=0.0392, hh=0.0175, radii=(0.0100, 0.0060), base=-0.014, height=0.0186 + DEEP, roll=0.0062, crown=0.0026)
STUD = (-0.0050, 0.0250)


def level(panel: dict, u: float, v: float) -> float:
    """Height of a cushion's face at a place on it, its rolled edge included."""
    du, dv = abs(u - panel["centre"][0]), abs(v - panel["centre"][1])
    top = panel["height"] + panel["crown"] * max(1.0 - (du / panel["hw"]) ** 2, 0.0) * max(1.0 - (dv / panel["hh"]) ** 2, 0.0)
    near = min(panel["hw"] - du, panel["hh"] - dv, panel["roll"]) / panel["roll"]
    return top - panel["roll"] * (1.0 - math.sqrt(max(1.0 - (1.0 - max(near, 0.0)) ** 2, 0.0)))


def build(tailor, box: Box) -> list:
    """Bellows pocket: a wide base, a padded front with a centre pleat, a flap and a gold button."""
    side = box.side
    tag = "L" if side > 0 else "R"
    body, flap = bmesh.new(), bmesh.new()
    cushion(body, box, **BASE)
    cushion(body, box, **FRONT)
    cushion(flap, box, **FLAP)
    # The pleat follows the padded face, goes in under the flap and round the lower edge into the base.
    down = np.r_[np.linspace(0.013, -0.0330, 12), -0.0355, -0.0375, -0.0390, -0.0398]
    for section, bm in ((PLEAT, body), (PLEAT_LINE, tailor.sewn)):
        rows = [[box.place(x, v, level(FRONT, 0.0, v) + h) for x, h in section] for v in down]
        geo.grid_faces(bm, geo.add_rows(bm, rows), closed_u=False)

    def sew(path, panel, count):
        pts = [box.place(p[0], p[1], level(panel, p[0], p[1]) + SUNK) for p in path]
        geo.dashes(tailor.sewn, pts, [box.facing(p[0]) for p in path], dash=0.0046, gap=0.0030, width=STITCH, lift=0.0,
                   count=count)

    sew(_lower_part(0.0300, 0.0300, (0.0070, 0.004), -0.0040, 0.012, 0.02), FRONT, 15)
    sew(_lower_part(0.0328, 0.0113, (0.0055, 0.004), 0.0268, 0.037, 0.045), FLAP, 13)
    button = bmesh.new()
    u, v = STUD
    geo.lathe(button, [(0.0, 0.0074), (0.0037, 0.0070), (0.0067, 0.0055), (0.0085, 0.0030), (0.0088, 0.0008), (0.0083, -0.0010)],
              box.place(u, v, level(FLAP, u, v) - 0.0001), box.facing(u), n=20)
    m = tailor.matrix
    return [geo.make_object(f"R5_Pocket_{tag}", body, tailor.cloth, m, subsurf=1),
            geo.make_object(f"R5_PocketFlap_{tag}", flap, tailor.cloth, m, subsurf=1),
            geo.make_object(f"R5_PocketButton_{tag}", button, tailor.mats["gold"], m, subsurf=2)]
