"""Cloth of the uniform: soft rolls and pinches pushed into the cage along its normals.

A roll or pinch runs along a line that rises and falls round the limb, fades out over part of the
girth and is steeper on one side, so no two are alike and none makes a full even ring.
Angles are degrees round the limb as suit_cage counts them.
"""

from __future__ import annotations

import numpy as np

from .suit_cage import ARM_RINGS, ARM_SPAN, Cage, arm_theta, leg_theta, smooth


def around(theta: np.ndarray, centre: float, half: float) -> np.ndarray:
    """1 at centre, easing to 0 at half degrees either way."""
    d = np.abs((theta - centre + 180.0) % 360.0 - 180.0)
    return smooth(1.0 - d / half)


def line(d: np.ndarray, above: float, below: float) -> np.ndarray:
    return np.exp(-((d / np.where(d > 0, above, below)) ** 2))


def leg_folds(theta, z, side: int, knee: float, hip: float) -> np.ndarray:
    """knee and hip are 0 in the A-pose and 1 at a right angle more bend."""
    front, back = around(theta, 0.0, 115.0), around(theta, 180.0, 115.0)
    inner, outer = around(theta, -90.0, 100.0), around(theta, 90.0, 80.0)
    c, s = np.cos(np.radians(theta)), np.sin(np.radians(theta))
    rad = np.radians(theta)
    lazy = np.sin(rad * 2 + 0.7 * side) * 0.6 + np.sin(rad * 3 + 1.9 + 0.8 * side) * 0.4  # slow unevenness
    v = 0.0012 * side  # the two legs differ a little
    k = float(np.clip(knee, 0.0, 1.0))
    tight = 1.0 - 0.6 * k * around(theta, 0.0, 95.0)  # the bent knee is stretched
    loose = 1.0 - 0.7 * k * back  # rolls behind the knee are used up by the bend itself
    seat = loose * (1.0 - 0.75 * float(smooth(np.array(hip / 0.6))))  # a swung thigh stretches or closes the seat
    out = np.zeros_like(z)
    # The big roll at the knee: it hangs over the tuck below, high in front, low behind.
    z0 = 0.1905 + v + 0.0035 * c + 0.0018 * lazy
    out += (0.0100 * front + 0.0070 * inner + 0.0080 * back + 0.0030 * outer + 0.0008 * lazy) * tight * loose * line(z - z0, 0.0175 + 0.014 * k * np.clip(c, 0.0, 1.0), 0.0110)
    # The tuck under it.
    z0 = 0.1735 + v + 0.0035 * c + 0.0012 * np.sin(rad * 2 + 1.0 * side)
    out -= (0.0062 * front + 0.0050 * inner + 0.0056 * back + 0.0026 * outer) * tight * line(z - z0, 0.0055, 0.0050)
    # Blousing over the cuff.
    z0 = 0.1655 + 0.0010 * np.sin(rad * 2 + 1.2)
    out += (0.0026 + 0.0006 * lazy) * line(z - z0, 0.0050, 0.0080)
    # Behind the thigh: a second roll, slanting down to the inside, between two deep tucks.
    slant = 0.0060 * s
    out -= 0.0040 * loose * around(theta, 186.0, 104.0) * line(z - (0.2125 + 0.5 * v + 0.8 * slant), 0.0075, 0.0070)
    out += 0.0048 * seat * around(theta, 176.0, 112.0) * line(z - (0.2315 + v + slant), 0.0130, 0.0120)
    out -= 0.0066 * seat * around(theta, 190.0, 108.0) * line(z - (0.2520 + 1.2 * slant), 0.0085, 0.0070)
    # In front the thigh swells softly; short pulls run from the inside towards the knee.
    out += 0.0034 * around(theta, -28.0, 78.0) * line(z - (0.2280 - 0.010 * np.sin(np.radians(theta + 40.0))), 0.0110, 0.0090)
    out -= 0.0036 * around(theta, -48.0, 74.0) * line(z - (0.2115 - 0.011 * np.sin(np.radians(theta + 60.0))), 0.0050, 0.0055)
    # More bend: the cloth bunches behind the knee.
    out += 0.0030 * k * around(theta, 180.0, 90.0) * (line(z - 0.2420, 0.011, 0.008) + line(z - 0.2050, 0.008, 0.011))
    out -= 0.0034 * k * around(theta, 180.0, 100.0) * line(z - 0.2240, 0.006, 0.006)
    out += 0.0034 * k * around(theta, 0.0, 70.0) * line(z - 0.2240, 0.018, 0.016)
    return out


def arm_folds(angle, t, side: int, elbow: float, inner: float) -> np.ndarray:
    """inner is the angle of the inside of the elbow, elbow its extra bend, 1 at 90 degrees."""
    a = np.radians(angle)
    e = float(np.clip(elbow, 0.0, 1.2))
    out = np.zeros_like(t)
    # Soft drag lines from the armpit and a crease at the inside of the elbow.
    out -= 0.0026 * around(angle, 165.0, 85.0) * line(t - (0.052 + 0.010 * np.cos(a - 1.2)), 0.0065, 0.0055)
    out += 0.0022 * around(angle, 140.0, 95.0) * line(t - (0.068 + 0.006 * np.cos(a)), 0.0090, 0.0080)
    out -= 0.0028 * around(angle, 100.0 + 12 * side, 85.0) * line(t - (0.086 + 0.009 * np.sin(a + 0.4)), 0.0060, 0.0050)
    out += 0.0024 * around(angle, 60.0, 130.0) * line(t - (0.098 + 0.003 * np.sin(a)), 0.0060, 0.0080)
    out -= 0.0020 * around(angle, 250.0, 70.0) * line(t - (0.094 - 0.008 * np.sin(a)), 0.0060, 0.0050)
    out *= 1.9
    out += 0.0065 * e * around(angle, inner, 95.0) * (line(t - 0.060, 0.008, 0.012) + line(t - 0.100, 0.006, 0.008))
    out -= 0.0030 * e * around(angle, inner, 110.0) * line(t - 0.083, 0.006, 0.006)
    out += 0.0030 * e * around(angle, inner + 180.0, 70.0) * line(t - 0.082, 0.014, 0.014)
    return out


def stroke(co, normal, points, amp: float, above: float, below: float, facing) -> np.ndarray:
    """One brush stroke along a polyline: the push fades to its ends and to its sides."""
    pts = np.array(points, float)
    best = np.full(len(co), 1e9)
    at = np.zeros(len(co))
    rise = np.zeros(len(co))
    n = len(pts) - 1
    for k in range(n):
        a, ab = pts[k], pts[k + 1] - pts[k]
        u = np.clip(((co - a) @ ab) / (ab @ ab), 0.0, 1.0)
        d = co - (a + u[:, None] * ab)
        dist = np.linalg.norm(d, axis=1)
        closer = dist < best
        best = np.where(closer, dist, best)
        at = np.where(closer, (k + u) / n, at)
        rise = np.where(closer, d[:, 2], rise)
    g = np.exp(-((best / np.where(rise > 0, above, below)) ** 2))
    return amp * g * np.sin(np.pi * np.clip(at, 0.04, 0.96)) ** 0.7 * (normal @ np.array(facing, float) > 0.05)


def strokes(co, normal) -> np.ndarray:
    """Pull lines that cross from the body into a limb: crotch, seat, armpit and waist."""
    out = np.zeros(len(co))
    front, back = (0, -1, 0), (0, 1, 0)
    for m in (1, -1):
        def path(*pts, m=m):
            return [(p[0] * m, p[1], p[2]) for p in pts]

        j = 0.002 * m
        out += stroke(co, normal, path((0.004, -0.080, 0.262), (0.030, -0.088, 0.268 + j), (0.066, -0.092, 0.284)), -0.0030, 0.0075, 0.0065, front)
        out += stroke(co, normal, path((0.014, -0.080, 0.252), (0.040, -0.084, 0.252), (0.070, -0.082, 0.262)), 0.0024, 0.0080, 0.0080, front)
        out += stroke(co, normal, path((0.012, 0.084, 0.256), (0.042, 0.092, 0.254 - j), (0.088, 0.074, 0.262)), -0.0034, 0.0070, 0.0070, back)
        out += stroke(co, normal, path((0.020, 0.098, 0.290), (0.055, 0.098, 0.288), (0.085, 0.080, 0.292)), 0.0045, 0.0170, 0.0170, back)
        out += stroke(co, normal, path((0.050, -0.086, 0.452 + j), (0.076, -0.076, 0.440), (0.096, -0.040, 0.424)), -0.0024, 0.0080, 0.0065, front)
        # Above the belt the blouse sags: short soft rolls in front, longer ones round the flank.
        out += stroke(co, normal, path((0.020, -0.096, 0.377), (0.062, -0.088, 0.3745 + j), (0.100, -0.030, 0.380)), 0.0050, 0.0100, 0.0075, front)
        out -= stroke(co, normal, path((0.024, -0.094, 0.394 + j), (0.050, -0.090, 0.3905), (0.084, -0.066, 0.396)), 0.0036, 0.0060, 0.0056, front)
        out += stroke(co, normal, path((0.100, -0.056, 0.384), (0.104, 0.0, 0.378), (0.098, 0.056, 0.386)), 0.0056, 0.0110, 0.0090, (m, 0, 0))
        out += stroke(co, normal, path((0.098, -0.040, 0.402), (0.102, 0.0, 0.397 - j), (0.094, 0.040, 0.405)), -0.0044, 0.0056, 0.0056, (m, 0, 0))
        out += stroke(co, normal, path((0.096, -0.050, 0.418 + j), (0.100, -0.010, 0.413), (0.094, 0.030, 0.420)), 0.0026, 0.0090, 0.0080, (m, 0, 0))
    return out


def displacement(cage: Cage, normal: np.ndarray, flex: dict) -> np.ndarray:
    """How far each cage vertex moves along its normal. flex[side] = (hip, knee, elbow, inner angle)."""
    co = cage.co
    out = strokes(co, normal)
    for side in (1, -1):
        hip, knee, elbow, inner = flex[side]
        theta = np.degrees(leg_theta(np.arange(len(cage.leg[side][0]))))
        for ring in cage.leg[side][1:]:
            out[ring] += leg_folds(theta, co[ring][:, 2], side, knee, hip)
        angle = np.degrees(arm_theta(np.arange(len(cage.arm[side][0]))))
        for j, ring in enumerate(cage.arm[side][1:], 1):
            t = np.full(len(ring), 0.004 + ARM_SPAN * j / ARM_RINGS)
            out[ring] += arm_folds(angle, t, side, elbow, inner) * float(smooth(np.array(j / 6.0)))
    return out
