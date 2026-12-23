"""Sewn details of the uniform: seams, placket, fly, belt loops and collar."""

from __future__ import annotations

import math

import bmesh
import numpy as np
from mathutils import Matrix, Vector

from bust import geo

from .suit_bind import Binding, resample
from .suit_cage import arm_point, leg_point, smooth, table, torso_point

# Across a pressed-open seam: two flat lips with a groove between them. (offset, height)
SEAM = [(-0.0062, -0.0008), (-0.0054, 0.0), (-0.0038, 0.0005), (-0.0016, 0.0007), (-0.0008, 0.0004), (0.0, -0.0008),
        (0.0008, 0.0004), (0.0016, 0.0007), (0.0038, 0.0005), (0.0054, 0.0), (0.0062, -0.0008)]
# The shaded bottom of a groove, in the thread's colour: it keeps a seam readable from afar.
GROOVE = [(-0.0006, 0.0002), (0.0, 0.0001), (0.0006, 0.0002)]
STITCH_X = 0.0036
ON_SEAM = 0.0003  # a stitch's middle lies a little under the lip's top, so more than half of it is sunk


def band(half: float, height: float) -> list:
    """Cross-section of a flat band with rolled edges."""
    side = [(half, -0.0010), (half - 0.0002, height * 0.55), (half - 0.0012, height), (half - 0.0030, height * 0.92),
            (half * 0.45, height)]
    return [(-x, h) for x, h in side] + [(x, h) for x, h in reversed(side)]


class Tailor:
    def __init__(self, bind: Binding, mats, cloth, thread, matrix: Matrix, middle: np.ndarray) -> None:
        self.bind, self.mats, self.cloth, self.thread, self.matrix = bind, mats, cloth, thread, matrix
        self.middle = middle  # the seat seam: from the fly under the crotch up to the back of the belt
        self.lips = bmesh.new()
        self.sewn = bmesh.new()

    def _across(self, line: np.ndarray):
        """Rest frames along a line on the cloth: position and the direction across it."""
        p, n = self.bind.lay(line, posed=False)
        tangent = np.gradient(p, axis=0)
        side = np.cross(tangent, n)
        return p, side / np.linalg.norm(side, axis=1)[:, None]

    def strip(self, line, section, step: float = 0.0035, bm=None, taper: int = 0) -> None:
        """A raised strip along a line of the rest suit. taper sinks its last rows into the cloth."""
        line = resample(line, step)
        p, side = self._across(line)
        cols = []
        for x, h in section:
            q, n = self.bind.lay(p + side * x)
            sink = np.zeros(len(q))
            if taper:
                k = np.minimum(np.arange(len(q)), np.arange(len(q))[::-1])
                sink = 0.0022 * (1.0 - smooth(k / taper))
            cols.append(q + n * (h - sink)[:, None])
        rows = np.stack(cols, axis=1)
        bm = bm or self.lips
        geo.grid_faces(bm, geo.add_rows(bm, [[Vector(v) for v in r] for r in rows]), closed_u=False)

    def stitch(self, line, offset: float = 0.0, height: float = -0.0002, dash=0.0048, gap=0.0030, width=0.00062) -> None:
        line = resample(line, 0.003)
        p, side = self._across(line)
        rest = p + side * offset
        length = float(np.linalg.norm(np.diff(rest, axis=0), axis=1).sum())
        q, n = self.bind.lay(rest)
        geo.dashes(self.sewn, q + n * height, n, dash=dash, gap=gap, width=width, lift=0.0,
                   count=max(int(length / (dash + gap)), 1))

    def seam(self, line, taper: int = 3) -> None:
        self.strip(line, SEAM, taper=taper)
        self.strip(line, GROOVE, bm=self.sewn, taper=taper)
        # The stitches stop where the lips begin to sink away.
        inside = resample(line, 0.0035)
        inside = inside[taper:len(inside) - taper] if taper else inside
        for x in (-STITCH_X, STITCH_X):
            self.stitch(inside, x, height=ON_SEAM)

    def finish(self) -> list:
        return [geo.make_object("R5_SuitSeams", self.lips, self.cloth, self.matrix, subsurf=1),
                geo.make_object("R5_SuitStitches", self.sewn, self.thread, self.matrix, subsurf=0)]


def seams(tailor: Tailor) -> None:
    # Placket from the belt to the collar.
    line = [torso_point(z, 0.0) - [0, 0.004, 0] for z in np.linspace(0.360, 0.508, 40)]
    tailor.strip(line, band(0.0118, 0.0017))
    for x in (-0.0092, 0.0092):
        tailor.stitch(line, x, height=0.0012)
    for x in (-0.0121, 0.0121):
        tailor.strip(line, [(x + d, h) for d, h in GROOVE], bm=tailor.sewn)
    # Fly: a flap on the wearer's left, stitched in a curve that ends at the crotch.
    fly = [torso_point(z, 0.0) - [0, 0.004, 0] for z in np.linspace(0.336, 0.272, 20)]
    flap = [(-0.0008, -0.0010), (0.0, 0.0010), (0.0014, 0.0014), (0.0070, 0.0010), (0.0130, 0.0003), (0.0138, -0.0010)]
    tailor.strip([p for p in fly], [(-x, h) for x, h in flap][::1], taper=2)
    curve = [(0.0125, 0.336), (0.0125, 0.300), (0.0115, 0.290), (0.0085, 0.282), (0.0035, 0.2765)]
    tailor.stitch([(x, -0.11, z) for x, z in curve])
    tailor.strip(fly, GROOVE, bm=tailor.sewn, taper=2)
    under = tailor.middle
    tailor.strip(under, SEAM, taper=3)
    tailor.strip(under, GROOVE, bm=tailor.sewn, taper=3)
    for x in (-STITCH_X, STITCH_X):
        tailor.stitch(under[under[:, 1] > 0.066], x, height=ON_SEAM)
    for side in (1, -1):
        mirror = np.array([side, 1.0, 1.0])
        outer = [torso_point(z, math.pi / 2 + 0.10) for z in np.linspace(0.348, 0.300, 10)]
        outer += [leg_point(z, math.radians(97.0 + 11.0 * float(smooth(np.array((0.292 - z) / 0.05))))) for z in np.linspace(0.292, 0.150, 30)]
        tailor.seam(np.array(outer) * mirror)
        flank = [torso_point(z, math.pi / 2 + 0.10) for z in np.linspace(0.348, 0.416, 18)]
        tailor.seam(np.array(flank) * mirror)
        # On the rear of the arm, where it never draws the outline of the A-pose or the aim. It comes out of the
        # shoulder from under the cape, so its upper end shows in no pose.
        sleeve = [arm_point(t, math.radians(-8.0 - 50.0 * float(smooth(np.array((t + 0.014) / 0.058))))) for t in np.linspace(-0.014, 0.128, 48)]
        tailor.seam(np.array(sleeve) * mirror)


# angle from the front in degrees: top height, bottom height, top reach, bottom reach
COLLAR = [
    (0.0, 0.5330, 0.4960, 0.0690, 0.0815),
    (15.0, 0.5365, 0.4960, 0.0690, 0.0810),
    (40.0, 0.5425, 0.5000, 0.0690, 0.0790),
    (80.0, 0.5495, 0.5080, 0.0690, 0.0760),
    (130.0, 0.5535, 0.5100, 0.0690, 0.0745),
    (180.0, 0.5540, 0.5100, 0.0690, 0.0740),
]


def collar(tailor: Tailor) -> list:
    """A stand-up collar: a soft thick band whose ends part a little above the clasp."""
    thick = 0.0052
    bm = bmesh.new()
    rows = []
    n = 56
    ends = 5.0
    section = []
    for v, u in ((0.0, 0.0), (0.0, 1.0), (0.25, 1.0), (0.5, 1.0), (0.75, 1.0), (0.93, 1.0), (1.0, 0.82), (1.0, 0.5), (1.0, 0.18),
                 (0.93, 0.0), (0.75, 0.0), (0.5, 0.0), (0.25, 0.0)):
        section.append((v, u))
    for k in range(n + 1):
        s = k / n
        eased = 0.55 * s + 0.45 * float(smooth(np.array(s)))
        angle = ends + (360.0 - 2 * ends) * eased
        near = min(angle, 360.0 - angle)
        top, bottom, r_top, r_bottom = table(COLLAR, near)
        # The front corners are cut back in a curve, so the opening is a soft V.
        cut = float(smooth(np.array(1.0 - (near - ends) / 13.0)))
        top -= 0.0045 * cut
        end = min(k, n - k)
        pinch = (0.45, 0.85, 1.0)[min(end, 2)]
        a = math.radians(angle)
        row = []
        for v, u in section:
            z = bottom + (top - bottom) * (0.5 + (v - 0.5) * (1.0 if end else 0.97))
            r = r_bottom + (r_top - r_bottom) * v**0.85 + 0.0010 * math.sin(math.pi * v)
            r += (u - 0.5) * thick * pinch
            row.append(Vector((math.sin(a) * r * 0.985, 0.002 - math.cos(a) * r, z)))
        rows.append(row)
    made = geo.add_rows(bm, rows)
    geo.grid_faces(bm, made)
    for row, flip in ((made[0], True), (made[-1], False)):
        geo.cap(bm, row, sum((v.co for v in row), Vector()) / len(row), flip=flip)
    _floor(bm)
    line, normals = [], []
    for k in range(121):
        angle = 11.0 + 338.0 * k / 120
        top, bottom, r_top, r_bottom = table(COLLAR, min(angle, 360.0 - angle))
        v = 1.0 - 0.0062 / (top - bottom)
        top -= 0.0045 * float(smooth(np.array(1.0 - (min(angle, 360.0 - angle) - ends) / 13.0)))
        r = r_bottom + (r_top - r_bottom) * v**0.85 + 0.0010 * math.sin(math.pi * v) + thick * 0.5
        a = math.radians(angle)
        out = Vector((math.sin(a), -math.cos(a), 0.0))
        line.append(Vector((out.x * r * 0.985, 0.002 + out.y * r, bottom + (top - bottom) * v)) - out * 0.0004)
        normals.append(out)
    geo.dashes(tailor.sewn, line, normals, dash=0.0046, gap=0.0030, width=0.00060, lift=0.0, count=54)
    return [geo.make_object("R5_Collar", bm, tailor.cloth, tailor.matrix, subsurf=2)]


def _floor(bm) -> None:
    """Closes the well between the collar and the neck: a shallow funnel from the collar's inner wall into the neck."""
    rows = []
    for t in (0.0, 0.12, 0.35, 0.6, 0.85, 1.0):
        row = []
        for k in range(48):
            angle = 360.0 * k / 48
            top, _, reach, _ = table(COLLAR, min(angle, 360.0 - angle))
            low = top - 0.0060 - 0.0045 * float(smooth(np.array(1.0 - (min(angle, 360.0 - angle) - 5.0) / 13.0)))
            r = (reach - 0.0018) * (1 - t) + 0.046 * t
            z = low * (1 - t) + 0.5415 * t - 0.0012 * math.sin(math.pi * t)
            a = math.radians(angle)
            row.append(Vector((math.sin(a) * r * 0.985, 0.002 - math.cos(a) * r, z)))
        rows.append(row)
    geo.grid_faces(bm, geo.add_rows(bm, rows))
