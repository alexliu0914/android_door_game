"""The poses and short cycles the R3 deliverables use."""

from __future__ import annotations

import math

from . import spec
from .rig import Pose

A_POSE = Pose()
TOE_REACH = 0.150  # ankle to the tip of the sole
HEEL_REACH = 0.075

HOLD = Pose(
    name="hold",
    gun=((-0.030, -0.121, 0.428), 70.0, -7.0, 0.0),
    grip_r=True, grip_l=True, curl_l=1.25, curl_r=1.35,
    shrug_l=(-0.004, -0.022, 0.0), shrug_r=(0.004, -0.024, 0.0),
    head=(0.0, 10.0, 0.0), cape_lift=0.010,
    foot_l=(spec.ANKLE_X + 0.006, -0.012, spec.ANKLE_Z, 0.0, 16.0),
    foot_r=(spec.ANKLE_X + 0.006, 0.010, spec.ANKLE_Z, 0.0, 10.0),
)


def shoot(recoil: float = 0.0) -> Pose:
    """Aiming down the lane. recoil 0..1 kicks the weapon back and rocks the body."""
    back = 0.016 * recoil
    return Pose(
        name="shoot",
        twist=-46.0, lean=7.0 - 5.0 * recoil, hips=(0.0, 0.004 * recoil, -0.018),
        head=(0.0 - 3.0 * recoil, 40.0, 0.0),
        gun=((-0.052 - back * 0.7, -0.112 + back * 0.7, 0.452), 46.0, -1.0 - 7.0 * recoil, 0.0),
        grip_r=True, grip_l=True, curl_l=1.25, curl_r=1.35,
        shrug_l=(-0.006, -0.026, 0.004), shrug_r=(0.006, -0.020, 0.006), cape_lift=0.014,
        foot_l=(spec.ANKLE_X - 0.020, -0.070, spec.ANKLE_Z, 0.0, -4.0),
        foot_r=(spec.ANKLE_X + 0.010, 0.060, spec.ANKLE_Z, 0.0, 34.0),
    )


def run(phase: float = 0.25) -> Pose:
    """One frame of the run cycle, phase 0..1. The right hand carries the weapon."""
    p = phase * math.tau

    def foot(angle: float, side_x: float) -> tuple:
        swing = math.sin(angle)
        lift = max(math.cos(angle), 0.0)
        pitch = 34.0 * max(-swing, 0.0) + 22.0 * lift - 12.0 * max(swing, 0.0)
        # The foot turns about the ankle, so the ankle rises to keep the toe or heel on the ground.
        tilt = math.sin(math.radians(pitch))
        clear = TOE_REACH * max(tilt, 0.0) + HEEL_REACH * max(-tilt, 0.0)
        return (side_x, -0.074 * swing + 0.012, spec.ANKLE_Z + 0.050 * lift**0.8 + clear, pitch, 4.0)

    bob = 0.010 * abs(math.sin(p))
    swing = math.sin(p)
    return Pose(
        name="run",
        hips=(0.0, 0.0, -0.018 + bob), lean=15.0, twist=9.0 * swing, roll=2.5 * swing,
        head=(-9.0, -5.0 * swing, 0.0),
        foot_l=foot(p, spec.ANKLE_X - 0.022), foot_r=foot(p + math.pi, spec.ANKLE_X - 0.022),
        wrist_l=(0.176, 0.020 + 0.085 * swing, 0.392 + 0.030 * abs(swing)), curl_l=1.5,
        hand_l=((0.15, -0.55 + 0.9 * swing, -0.75), (-1.0, 0.0, 0.0)),
        gun=((-0.128, -0.118 + 0.012 * swing, 0.412 + 0.5 * bob), 10.0, -6.0 + 5.0 * swing, -8.0),
        grip_r=True, curl_r=1.35, shrug_r=(0.0, -0.016, 0.0), cape_lift=0.006,
    )


POSES = {"a_pose": A_POSE, "hold": HOLD, "shoot": shoot(0.0), "run": run(0.25)}
