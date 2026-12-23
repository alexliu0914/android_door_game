"""The soldier's poses and its run cycle. All numbers are checked by checks/check_poses.py."""

from __future__ import annotations

import math

from bust import spec
from bust.rig import Pose

# Side outline of the boot's sole under the ankle: (y, z), measured on parts5/boots.py.
SOLE = ((-0.1425, -0.1500), (-0.1446, -0.1497), (-0.1461, -0.1489), (-0.1472, -0.1474), (-0.1480, -0.1430), (-0.1483, -0.1280),
        (0.0730, -0.1500), (0.0766, -0.1489), (0.0785, -0.1430), (0.0788, -0.1280))


def foot(x: float, y: float, clear: float = 0.0, pitch: float = 0.0, yaw: float = 8.0) -> tuple:
    """An ankle placed so that the lowest point of the pitched sole is clear above the ground."""
    a = math.radians(pitch)
    low = min(v * math.cos(a) + u * math.sin(a) for u, v in SOLE)
    return (x, y, clear - low, pitch, yaw)


def _track(table, u: float) -> tuple:
    """Smooth periodic lookup (Catmull-Rom with uneven keys) in rows of (phase, value...)."""
    u %= 1.0
    n = len(table)
    i = max(k for k in range(n) if table[k][0] <= u)

    def row(k: int):
        turn, k = divmod(k, n)
        return table[k][0] + turn, table[k][1:]

    (t0, a), (t1, b), (t2, c), (t3, d) = (row(k) for k in (i - 1, i, i + 1, i + 2))
    f = (u - t1) / (t2 - t1)
    out = []
    for p, q, r, s in zip(a, b, c, d):
        m1 = (r - p) / (t2 - t0) * (t2 - t1)
        m2 = (s - q) / (t3 - t1) * (t2 - t1)
        out.append((2 * f**3 - 3 * f * f + 1) * q + (f**3 - 2 * f * f + f) * m1 + (3 * f * f - 2 * f**3) * r
                   + (f**3 - f * f) * m2)
    return tuple(out)


# One leg over a stride: phase, ankle x, ankle y (back is +), sole clearance, pitch (toe down +). At 0 the
# foot lands far ahead while the other one, at 0.5, leaves the ground far behind with its sole to the rear.
# At 0.25 it stands under the body while the other, at 0.75, passes it with the heel tucked up. The feet
# land near the middle line; the passing one swings out round the standing leg.
STRIDE = (
    (0.00, 0.056, -0.107, 0.000, -4.0),
    (0.07, 0.057, -0.075, 0.000, 0.0),
    (0.16, 0.059, -0.030, 0.000, 0.0),
    (0.25, 0.060, 0.012, 0.000, 4.0),
    (0.33, 0.060, 0.044, 0.000, 16.0),
    (0.41, 0.058, 0.082, 0.000, 40.0),
    (0.50, 0.056, 0.114, 0.010, 68.0),
    (0.58, 0.064, 0.118, 0.040, 88.0),
    (0.67, 0.080, 0.092, 0.075, 98.0),
    (0.75, 0.088, 0.050, 0.082, 78.0),
    (0.83, 0.080, -0.014, 0.060, 36.0),
    (0.90, 0.066, -0.080, 0.030, 2.0),
    (0.95, 0.058, -0.110, 0.006, -10.0),
)
A_POSE = Pose()
HOLD = Pose(
    name="hold",
    twist=-8.0, lean=2.0, hips=(0.0, 0.0, -0.018), head=(-1.0, 14.0, 0.0),
    gun=((-0.0345, -0.1775, 0.4540), 54.0, 10.0, 1.0), grip_r=True, grip_l=True, curl_l=1.3, curl_r=1.3,
    shrug_l=(0.0030, -0.0420, -0.0120), shrug_r=(-0.0040, -0.0170, -0.0160),
    elbow_l=(1.6998, 0.1562, 0.0564), elbow_r=(-1.0500, 0.5964, -0.5034), cape_lift=0.010,
    foot_l=foot(0.124, -0.036, yaw=14.0), foot_r=foot(0.124, 0.012, yaw=28.0),
)
SHOOT = Pose(
    name="shoot",
    twist=-40.0, lean=6.5, hips=(0.0, 0.0, -0.023), head=(-4.0, 36.0, 0.0),
    gun=((-0.0473, -0.1770, 0.4690), 46.0, -4.0, 0.0), grip_r=True, grip_l=True, curl_l=1.3, curl_r=1.3,
    shrug_l=(-0.004, -0.050, -0.012), shrug_r=(0.004, -0.042, -0.016),
    elbow_l=(2.197, -1.9674, -0.7644), elbow_r=(-0.1739, 0.7576, -0.1082), cape_lift=0.010,
    foot_l=foot(0.106, -0.078, yaw=8.0), foot_r=foot(0.122, 0.062, yaw=32.0),
)


def run_cycle(phase: float, mode: str = "hold") -> Pose:
    """A frame of the run, phase 0..1. At 0 the left foot lands ahead and the right one kicks off behind; at 0.25
    the left foot is under the body and the right one passes it; 0.5 and 0.75 are their mirror images.
    mode "hold": the right hand carries the gun beside the body; "shoot": both hands fire forward."""
    p = phase * math.tau
    swing = math.cos(p)  # +1: left leg in front, so the left arm is behind
    aiming = mode == "shoot"
    twist = -39.0 + 1.5 * swing if aiming else 7.0 * swing
    # The body leans into the run and tips over the leg that pushes off, given here along the way it runs.
    ahead, aside = (12.0, -4.0 * swing) if aiming else (18.0, -7.0 * swing)
    c, s = math.cos(math.radians(twist)), math.sin(math.radians(twist))

    def leg(u: float, side: int) -> tuple:
        # The feet follow the hips when the body is turned, so the stride stays within reach.
        x, y, clear, pitch = _track(STRIDE, u)
        return foot(x, y + side * spec.HIP[0] * s, max(clear, 0.0), pitch, 4.0)

    common = dict(
        twist=twist, lean=ahead * c + aside * s, roll=aside * c - ahead * s,
        hips=(0.0, -0.008, -0.026 - 0.008 * math.cos(2.0 * p)), foot_l=leg(phase, 1), foot_r=leg(phase + 0.5, -1),
        grip_r=True, curl_r=1.3,
    )
    if aiming:
        return Pose(
            name="run_shoot", **common, head=(-7.0, -twist * 0.92, 0.0),
            gun=(SHOOT.gun[0], SHOOT.gun[1], SHOOT.gun[2] - 4.0 + 0.6 * math.cos(2.0 * p), SHOOT.gun[3]), grip_l=True, curl_l=1.3,
            shrug_l=SHOOT.shrug_l, shrug_r=SHOOT.shrug_r, elbow_l=SHOOT.elbow_l, elbow_r=SHOOT.elbow_r, cape_lift=0.010,
        )
    back = 0.5 + 0.5 * swing
    # The free arm passes the body stretched low, but goes wide and higher while its own knee comes up (0.75).
    swing_out = 1.0 - swing**2
    lifts = swing_out * (0.5 - 0.5 * math.sin(p))
    return Pose(
        name="run_hold", **common, head=(-12.0, -6.0 * swing, 1.0 * swing),
        gun=((-0.2130, -0.1240 + 0.010 * (1.0 - back), 0.4690), -9.0, -8.0 + 4.0 * (1.0 - back), 6.0),
        elbow_r=(-0.7000, 0.2500, -1.2000), shrug_r=(-0.0070, -0.0230, -0.0130),
        wrist_l=(0.166 + 0.040 * back + 0.020 * lifts, -0.092 + 0.148 * back, 0.392 - 0.021 * back - 0.024 * swing_out + 0.030 * lifts), curl_l=1.35,
        elbow_l=(0.8, 0.6, -0.3), shrug_l=(0.0, -0.010 + 0.018 * back, 0.0),
        hand_l=(None, (-0.75, -0.66, 0.0)),
    )


RUN_HOLD = run_cycle(0.0, "hold")
RUN_SHOOT = run_cycle(0.0, "shoot")
POSES = {"a_pose": A_POSE, "hold": HOLD, "shoot": SHOOT, "run_hold": RUN_HOLD, "run_shoot": RUN_SHOOT, "run": RUN_HOLD}
