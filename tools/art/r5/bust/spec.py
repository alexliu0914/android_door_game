"""R5 copy of the R3/R4B spec. Proportions and colours of the infantry, measured from the turnaround (Reference B).

Lengths are metres. The turnaround was measured on a 1500 px wide copy: the front figure stands
768 px tall (helmet top y=38, ground y=806) and the model is 0.86 m, so 1 px = 0.00112 m.
The comment after a value gives the pixels it came from, so a later pass can re-measure.
"""

from __future__ import annotations

PX = 0.86 / 768.0
HEIGHT = 0.874
# R5: the R4B head (helmet, face, hair) is lifted this much, so the blue collar shows under the chin.
HEAD_LIFT = 0.012

# --- head and helmet -------------------------------------------------------------------------
HEAD_C = (0.0, -0.030, 0.651)  # eye line y=208..225
HEAD_R = (0.122, 0.126, 0.102)  # face 95 px half width; face plane 128 px ahead of the ear
CHIN_Z = 0.552  # y=305
FACE_UV = (0.26, 0.24)  # width and height the face texture covers, centred on the head
HELMET_C = (0.0, 0.004, 0.692)  # y=188
HELMET_R = (0.168, 0.172, 0.161)  # 150 px half width, 153 px half depth
HELMET_RIM_DEG = 123.0  # rim at y=275 on the sides and back
HELMET_FACE_DEG = 85.5  # brim at y=180 over the face
HELMET_FACE_HALF_DEG = 55.0  # the face opening is 100 px half wide on a 150 px shell
HELMET_THICK = 0.010
HELMET_ARCH_DEG = 9.0  # R4B: the opening's top edge drops this much towards its corners
HELMET_CHEEK_DEG = 16.0  # R4A: how much lower the shell reaches beside the face
STRIPE_HALF = 0.045  # 37 px at the brim, 45 px at the back
EAR_C = (0.164, 0.004, 0.651)  # y=225
EAR_R = 0.081  # blue housing 70 px
EAR_GOLD_R = 0.068  # 50 px disc inside a 55 px ring
EAR_OUT = 0.213  # outer face at 174 px

# --- torso -----------------------------------------------------------------------------------
# (z, centre y, half width, half depth, superellipse power)
TORSO = [
    (0.280, 0.004, 0.098, 0.086, 2.5),
    (0.302, 0.004, 0.114, 0.099, 2.5),
    (0.334, -0.002, 0.113, 0.102, 2.5),
    (0.367, -0.002, 0.104, 0.097, 2.5),  # belt, 92 px
    (0.420, -0.001, 0.101, 0.092, 2.5),
    (0.470, 0.000, 0.098, 0.086, 2.4),  # chest, 85 px
    (0.512, 0.000, 0.078, 0.072, 2.2),
    (0.540, 0.000, 0.052, 0.052, 2.0),
    (0.562, 0.000, 0.046, 0.046, 2.0),
]
TORSO_BOTTOM_Z = 0.268
NECK_PIVOT = (0.0, -0.004, 0.55)
HIP_PIVOT = (0.0, 0.0, 0.30)
BELT_Z = 0.367  # y=478
BELT_H = 0.034
STRAP_X = 0.054  # 48 px

# --- limbs -----------------------------------------------------------------------------------
SHOULDER = (0.116, 0.0, 0.476)  # y=385, 104 px out
UPPER_ARM = 0.082
FOREARM = 0.076
ARM_R = 0.043
A_POSE_ARM_DEG = 40.0  # from straight down
HAND_LEN = 0.094  # 75 px, drawn large
HIP = (0.068, 0.0, 0.305)  # the legs spread from 60 px at the hip
THIGH = 0.084
SHIN = 0.078
ANKLE_Z = 0.150
LEG_R = 0.066  # 55 px, plus the fold
CUFF_R = 0.071
SOLE_H = 0.034  # 30 px
BOOT_LEN = 0.212  # 190 px
BOOT_W = 0.079  # 65 px half width, 70 at the toe
FOOT_TOE_OUT_DEG = 12.0
ANKLE_X = 0.088  # R5: cuff gap 0.050 m and sole gap 0.048 m on the turnaround

GUN_SCALE = 1.12  # Reference A draws the weapon large against the body

# --- gear ------------------------------------------------------------------------------------
PACK_C = (0.0, 0.126, 0.392)  # back view y=385..530, x +-113 px
PACK_SIZE = (0.250, 0.090, 0.160)
# Cape edge by angle from the front, degrees: (angle, horizontal reach, edge height).
CAPE_EDGE = [
    (0.0, 0.084, 0.540),
    (16.0, 0.110, 0.502),
    (38.0, 0.152, 0.446),
    (62.0, 0.182, 0.448),
    (90.0, 0.186, 0.466),
    (125.0, 0.186, 0.460),
    (150.0, 0.190, 0.448),
    (168.0, 0.197, 0.430),
    (180.0, 0.200, 0.410),
]
CAPE_NECK_R = 0.060
CAPE_NECK_Z = 0.556

# --- palette (sRGB hex, sampled from Reference B, then lifted to the unshaded colour) --------
PALETTE = {
    "helmet": "#1B3FB0",
    "stripe": "#F6E6CE",
    "gold": "#D8A441",
    "housing": "#2B3F9E",
    "skin": "#FBCFAC",
    "hair": "#2B170D",
    "uniform": "#20379A",
    "cape": "#F9740C",
    "leather": "#BF6A2B",
    "leather_dark": "#93501D",
    "belt": "#7B4A2A",
    "cream": "#F3E1CB",
    "boot": "#272D62",
    "sole": "#F1DEC6",
    "gun": "#333A66",
    "gun_grey": "#4C5273",
    "gun_cream": "#EFD7BB",
    "gun_orange": "#FA8A1A",
    "thread": "#E9C690",
    "thread_blue": "#5672D6",
    "blush": "#F27E62",
    "mouth": "#8C2A24",
    "tongue": "#F08A8C",
    "teeth": "#FBF8F2",
}


def hex_to_linear(value: str) -> tuple[float, float, float, float]:
    value = value.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(value[i : i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)
