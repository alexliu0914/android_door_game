"""R5 head: the approved R4B face with local fixes, the helmet, ear cups, hairline and chin strap."""

from __future__ import annotations

from bust import face, head
from bust.styles import STYLES


def build(mats, rig) -> list:
    st = STYLES["R5"]
    m = rig.head
    made = [face.build_head(st, mats, m), *face.build_eyes(st, mats, m), *face.build_lashes(st, mats, m),
            *face.build_mouth(st, mats, m), *face.build_brows(st, mats, m), *head.build_hair(mats, m, st),
            *head.build_helmet(mats, m), head.build_lining(mats, m, st), *head.build_ears(mats, m)]
    for obj in made:
        for old in ("R3_", "R4A_"):
            if obj.name.startswith(old):
                obj.name = "R5_" + obj.name[len(old):]
    return made
