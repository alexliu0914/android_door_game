"""Palette and rig constants of the P4-A6.0 infantry prototype.

Coordinates everywhere in tools/art are Godot's: metres, +Y up, -Z forward, +X the soldier's
right, origin between the feet on the ground.
"""

# sRGB hex from the P4-A6.0 spec, chapter 5. GOLD is the optional shoulder patch.
PALETTE_SRGB = {
    "helmet": "#2463E8",
    "helmet_light": "#438BFF",
    "stripe": "#F4F7FF",
    "uniform": "#2055BC",
    "trousers": "#173D91",
    "skin": "#FFBC85",
    "eye": "#151923",
    "pack": "#D99A42",
    "strap": "#925D2C",
    "boot": "#68412C",
    "glove": "#25334D",
    "gun": "#303746",
    "metal": "#B8C5D5",
    "gold": "#F2C230",
    # R2 shading steps: a second tone of the gun, the pack and the boots.
    "gun_light": "#4B566C",
    "pack_dark": "#BD8232",
    "pack_light": "#E8B062",
    "sole": "#3F2719",
}

# Animation parts, written to UV.x. The vertex shader moves each part as a rigid group about the
# pivot stored in UV2, so limbs are never told apart by height.
PART_TORSO = 0  # torso, belt, straps, backpack
PART_LEG_L = 1
PART_LEG_R = 2
PART_ARMS = 3  # both arms, gloves and the rifle: one group, so the hands stay on the gun
PART_HEAD = 4  # head, helmet, ear cups
PART_NAMES = ["torso", "leg_l", "leg_r", "arms", "head"]

HEIGHT = 0.9
HIP_Y = 0.29
WAIST_Y = 0.27
SHOULDER_Y = 0.475
NECK_Y = 0.52

# (y, z) of each part's joint, written to UV2.
PIVOTS = {
    PART_TORSO: (WAIST_Y, 0.0),
    PART_LEG_L: (HIP_Y, 0.0),
    PART_LEG_R: (HIP_Y, 0.0),
    PART_ARMS: (SHOULDER_Y, 0.0),
    PART_HEAD: (NECK_Y, 0.0),
}


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_to_srgb(code: str) -> tuple[float, float, float]:
    code = code.lstrip("#")
    return tuple(int(code[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def linear_color(name: str) -> tuple[float, float, float]:
    """glTF COLOR_0 is linear, so the sRGB palette is converted before it is written."""
    return tuple(srgb_to_linear(c) for c in hex_to_srgb(PALETTE_SRGB[name]))
