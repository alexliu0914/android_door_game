"""The low-poly gloves: one mitten with a thumb, laid out once on the flat hand of parts5/hands.py.

The high-poly glove is one sculpt whose vertices keep their order while it is bent round the gun or into a fist. The mitten's
points are pinned to spots of the flat sculpt and go wherever those spots go, so all three gloves share clean loops
across the knuckles. The grooves between the fingers are texture; at 5 mm they would cost more triangles than the rest of the hand.
"""

from __future__ import annotations

import math

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from parts5 import hands

from .lowpoly_fit import Piece, Source, fit, shoot, unit


class Flat:
    """The flat sculpt with the triangles of a posed glove, whose vertex order it shares."""

    def __init__(self, tri: np.ndarray) -> None:
        self.co, _, thumb, _, _ = hands._rest()
        self.tri = tri
        whole = thumb[tri]
        self.mitt = self._tree(np.where((whole < 0.5).all(1))[0])
        self.thumb = self._tree(np.where((whole > 0.5).any(1))[0])

    def _tree(self, pick: np.ndarray) -> tuple:
        return BVHTree.FromPolygons(self.co.tolist(), self.tri[pick].tolist(), all_triangles=True), pick

    def carry(self, tree: tuple, points: list, posed: np.ndarray) -> np.ndarray:
        """Where spots of the flat hand end up on the posed one."""
        out = []
        for p in points:
            spot, _, face, _ = tree[0].find_nearest(Vector(p))
            ids = self.tri[tree[1][face]]
            a, b, c = self.co[ids]
            m = np.linalg.lstsq(np.c_[b - a, c - a], np.array(spot) - a, rcond=None)[0]
            out.append(np.array([1.0 - m.sum(), *m]) @ posed[ids])
        return np.array(out)


def _mitt_rows(tree, fine: bool) -> list:
    """Sections across the fingers from the wrist to the tips, each running palm, little finger, back, first finger."""
    stations = (-0.013, 0.022, 0.042, 0.062, 0.0825) if fine else (-0.013, 0.036, 0.057, 0.076)
    back = (0.0255, 0.0090, -0.0090, -0.0275) if fine else (0.0200, -0.0220)
    palm = (-0.0215, 0.0195)
    rows = []
    for x in stations:
        spots = [((x, y, -0.06), (0, 0, 1)) for y in palm] + [((x, 0.08, -0.002), (0, -1, 0))]
        spots += [((x, y, 0.06), (0, 0, -1)) for y in back] + [((x, -0.08, -0.002), (0, 1, 0))]
        row = [shoot(tree, a, b) for a, b in spots]
        middle = np.array([x, 0.0, 0.0])
        rows.append([middle if p is None else p for p in row])
    return rows


def _thumb_rows(tree, fine: bool) -> list:
    axis = unit(hands.THUMB_TIP - hands.THUMB_BASE)
    up = unit(np.array([0.0, 0.0, 1.0]) - axis * axis[2])
    across = np.cross(axis, up)
    n = 5 if fine else 4
    rows = []
    for along in (0.002, 0.040, 0.063) if fine else (0.002, 0.060):
        at = hands.THUMB_BASE + axis * along
        row = []
        for a in -np.arange(n) * math.tau / n + math.pi / n:
            way = across * math.cos(a) + up * math.sin(a)
            spot = shoot(tree, at + way * 0.05, -way, 0.05)
            row.append(at + way * 0.010 if spot is None else spot)
        rows.append(row)
    return rows


def glove(source: Source, part: str, side: int, fine: bool) -> Piece:
    posed, tri = source.mesh[source.names(part)[0]]
    flat, piece = Flat(tri), Piece(part, 0.85)
    for tree, rows in ((flat.mitt, _mitt_rows(flat.mitt[0], fine)), (flat.thumb, _thumb_rows(flat.thumb[0], fine))):
        rows = [flat.carry(tree, row, posed) for row in rows]
        if tree is flat.mitt and not fine:  # the coarser cuff needs a wider wrist to close on
            rows[0] = (rows[0] - rows[0].mean(0)) * 1.12 + rows[0].mean(0)
        ids = piece.rows(rows)
        piece.cap(ids[-1], False)
        if tree is flat.thumb:
            piece.cut([r[0] for r in ids])
            thumb = [v for r in ids for v in r]
        else:  # back and palm are two islands, cut along the little and the first finger
            piece.cut([r[2] for r in ids])
            piece.cut([r[-1] for r in ids])
            piece.cut([ids[-1][k] for k in (-1, 0, 1, 2)])
    if side < 0:
        piece.faces = [f[::-1] for f in piece.faces]
    fit(piece, source.tree(part), 0.006, 0.5, 3, hold=thumb)  # its points lie on it already, and folded skin misleads the rays
    return piece
