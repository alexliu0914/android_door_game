"""The toy blaster. A separate set of objects in its own frame, so another weapon can replace it.

Local axes: the barrel points along -Y, +Z is up, the origin is on the bore line above the grip.
The outline follows Reference A (a two-handed carbine); the colours follow Reference B.
"""

from __future__ import annotations

import math

import bmesh
from mathutils import Matrix

from . import geo


def _part(name: str, material, matrix: Matrix, size, at, tilt: float = 0.0, bevel: float = 0.008,
          cuts: int = 1):
    bm = bmesh.new()
    place = Matrix.Translation(at) @ Matrix.Rotation(math.radians(tilt), 4, "X")
    geo.box(bm, size, place, cuts=cuts)
    return geo.make_object(name, bm, material, matrix, bevel=bevel, subsurf=1)


def build(mats: dict, matrix: Matrix) -> list:
    out = [
        _part("R3_Gun_Receiver", mats["gun"], matrix, (0.054, 0.152, 0.064), (0.0, -0.040, 0.010),
              bevel=0.014, cuts=2),
        _part("R3_Gun_Stock", mats["gun_grey"], matrix, (0.046, 0.060, 0.052), (0.0, 0.058, 0.004),
              bevel=0.016),
        _part("R3_Gun_Grip", mats["gun"], matrix, (0.036, 0.040, 0.076), (0.0, 0.020, -0.052),
              tilt=-14.0, bevel=0.012),
        _part("R3_Gun_GripInlay", mats["gun_cream"], matrix, (0.040, 0.022, 0.046),
              (0.0, 0.022, -0.056), tilt=-14.0, bevel=0.007),
        _part("R3_Gun_Handguard", mats["gun_grey"], matrix, (0.050, 0.076, 0.040),
              (0.0, -0.106, -0.016), bevel=0.012),
        _part("R3_Gun_Magazine", mats["gun_grey"], matrix, (0.030, 0.038, 0.050),
              (0.0, -0.044, -0.040), tilt=8.0, bevel=0.009),
        _part("R3_Gun_Panel", mats["gun_cream"], matrix, (0.058, 0.062, 0.024), (0.0, -0.050, 0.018),
              bevel=0.008),
        _part("R3_Gun_Rail", mats["gun_grey"], matrix, (0.022, 0.110, 0.014), (0.0, -0.040, 0.047),
              bevel=0.004),
        _part("R3_Gun_Sight", mats["gun"], matrix, (0.018, 0.030, 0.020), (0.0, -0.004, 0.060),
              bevel=0.005),
    ]
    barrel = bmesh.new()
    profile = [(0.0, 0.105), (0.024, 0.105), (0.026, 0.125), (0.026, 0.170), (0.022, 0.180)]
    geo.lathe(barrel, profile, (0.0, 0.0, 0.012), (0.0, -1.0, 0.0), n=20)
    out.append(geo.make_object("R3_Gun_Barrel", barrel, mats["gun"], matrix))
    muzzle = bmesh.new()
    profile = [(0.020, 0.176), (0.030, 0.177), (0.033, 0.190), (0.031, 0.206), (0.022, 0.210),
               (0.016, 0.202), (0.015, 0.180)]
    geo.lathe(muzzle, profile, (0.0, 0.0, 0.012), (0.0, -1.0, 0.0), n=20)
    out.append(geo.make_object("R3_Gun_Muzzle", muzzle, mats["gun_orange"], matrix))
    bore = bmesh.new()
    geo.lathe(bore, [(0.0, 0.184), (0.0165, 0.184), (0.0165, 0.194)], (0.0, 0.0, 0.012),
              (0.0, -1.0, 0.0), n=16)
    out.append(geo.make_object("R3_Gun_Bore", bore, mats["gun"], matrix, subsurf=1))
    return out
