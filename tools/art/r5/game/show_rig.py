"""Sheets that show the skeleton, the skin weights and how closely the skinned soldier follows the approved poses.

  python game/show_rig.py --blend rig.blend --out <folder> --sheets bones,weights,joints,poses [--threads 2] [--samples 24]

Every picture is path-traced in Blender (Cycles) from the high-poly soldier; bones, names and numbers are drawn over it.
A picture that exists in <folder>/parts is not rendered again. The numbers of the pose sheet are measured here, the way
deform_check.py does it, so they always belong to the model in the pictures.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import r5_main  # noqa: E402
from bust.rig import solve  # noqa: E402
from compose5 import INK, SOFT, fit  # noqa: E402
from game import clips  # noqa: E402
from game import deform_check as check  # noqa: E402
from game import skeleton as sk  # noqa: E402
from game.render_anim import CENTRE, MADE  # noqa: E402
from game.show_kit import Booth, Sheet, ends, key, linear, paint, painted_material, pale, shares, spot  # noqa: E402
from parts5 import poses  # noqa: E402

ZH = {"root": "根", "hips": "骨盆", "spine": "腰", "chest": "胸", "neck": "頸", "head": "頭", "shoulder": "肩", "upper_arm": "上臂",
      "forearm": "前臂", "hand": "手", "thigh": "大腿", "shin": "小腿", "foot": "腳", "weapon": "武器", "cape_back": "披肩後片",
      "pack": "背包", "palm": "手套張開", "fist": "手套握拳"}
EXTRA = ("pack", "palm_L", "fist_L")
TRUNK = ("head", "neck", "chest", "cape_back", "spine", "pack", "hips", "root")
CENTRAL, LEFT, RIGHT, ADDED, KEYS = "#0E8A6A", "#2F6FD6", "#C2417A", "#E07A00", "#7A3FC4"
WHY = (("pack", "背包要晚半拍才跟著彈，跟胸口綁死就像焊在身上"),
       ("palm_L", "左手托著槍管時，用張開的手套"),
       ("fist_L", "左手離開槍、擺臂跑步時，用握拳的手套"))
WHAT = (("IK 手 L", "左手位置與角度；持槍時自動黏在槍的前握把"), ("IK 手 R", "右手與槍的位置、角度；槍跟著右手走"),
        ("IK 腳 L / R", "兩腳落點與鞋底角度；踩地時與每秒 2.2 公尺的地面同速"),
        ("手肘方向 L / R", "手肘朝哪一側彎，避免往內折或穿過披肩"), ("膝蓋方向 L / R", "膝蓋朝前的方向，抬腿時不會翻面"))


def zh(bone: str) -> str:
    name, _, tag = bone.rpartition("_") if bone[-2:] in ("_L", "_R") else (bone, "", "")
    return {"L": "左", "R": "右"}.get(tag, "") + ZH[name]


def tint(bone: str) -> str:
    return ADDED if bone in EXTRA else LEFT if bone.endswith("_L") else RIGHT if bone.endswith("_R") or bone == "weapon" else CENTRAL


# --- sheet: skeleton --------------------------------------------------------------------------------
def bones_sheet(booth: Booth, out: Path) -> None:
    front, side = (0, 3, (-0.01, 0, 0.445), 0.98), (90, 3, (0, 0.0, 0.445), 0.98)
    booth.pose(sk.deltas(sk.rest_body()))
    s = Sheet("R5 骨架：25 根輸出骨骼與 8 個控制器", MADE + "。骨骼、名稱與引線是另外疊上去的標示", (2400, 2560))
    size = 1000
    for name, view, x0, w in (("bones_front", front, 28, 1400), ("bones_side", side, 1446, 926)):
        s.card(x0, 132, w, 1080, {"bones_front": "正面：四肢與武器", "bones_side": "左側面：軀幹、背包、披肩"}[name])
        im = pale(booth.shoot(name, view, size), 0.62)
        px, py = (x0 + (w - size) // 2, 186) if name == "bones_front" else (x0 + 6, 186)
        im = im if name == "bones_front" else im.crop((40, 0, 40 + 914, size))
        s.image.paste(im, (px, py))
        shift = 0 if name == "bones_front" else -40
        place = lambda p: (px + shift + spot(p, view, size)[0], py + spot(p, view, size)[1])  # noqa: E731
        mine = [b for b in sk.BONES if (b in TRUNK) == (name == "bones_side")]
        for b in sorted((b for b in sk.BONES if b not in EXTRA[1:]), key=lambda b: b in mine):
            a, t = ends(b, booth.posed)
            s.bone(place(a), place(t), tint(b) if b in mine else "#B4B9C4")
        rows = {1: [], -1: []}
        for b in mine:
            a, t = ends(b, booth.posed)
            at = a + (t - a) * {"palm_L": 0.62, "fist_L": 0.92, "hand_L": 0.28}.get(b, 0.45)
            left = tint(b) == RIGHT or name == "bones_side" and b not in ("pack", "cape_back")
            rows[1 if left else -1].append((place(at), f"{b}　{zh(b)}" + ("＊" if b in EXTRA else ""), tint(b)))
        if name == "bones_front":
            s.labels(rows[1], x0 + 282, 1, 420, 1180)
            s.labels(rows[-1], x0 + w - 330, -1, 420, 1180)
        else:
            s.labels(rows[1], x0 + 170, 1, 330, 1180)
            s.labels(rows[-1], x0 + w - 268, -1, 330, 1180)
    s.text(48, 1168, "藍＝角色左側　桃紅＝右側　綠＝中央　橘＊＝額外骨骼", 26, SOFT)
    _controllers(s, booth)
    _tables(s, booth)
    s.image.save(out / "rig_01_skeleton.jpg", quality=93)


def _controllers(s: Sheet, booth: Booth) -> None:
    """The aim pose with the eight controllers; the limbs they steer are drawn thin."""
    x0, y0, size, view = 28, 1232, 1060, (40, 14, (0.01, -0.03, 0.40), 1.10)
    body = clips.bodies("Aim")[0][0]
    booth.pose(key("Aim", 0))
    s.card(x0, y0, 1290, 1300, "控制器：只存在 .blend，不會進遊戲檔")
    im = pale(booth.shoot("controls", view, size), 0.55)
    px, py = x0 + 115, y0 + 60
    s.image.paste(im, (px, py))
    place = lambda p: (px + spot(p, view, size)[0], py + spot(p, view, size)[1])  # noqa: E731
    rows = {1: [], -1: []}
    for side, tag in sk.SIDES:
        for part, limb, word in (("elbow", body.arms, "手肘方向"), ("knee", body.legs, "膝蓋方向")):
            root, mid, end = (np.asarray(p) for p in limb[side][:3])
            pole = sk.pole_point(root, mid, end)
            colour = tint(f"x_{tag}")
            s.draw.line([place(root), place(mid), place(end)], fill=colour, width=7, joint="curve")
            _dashes(s, place(mid), place(pole), KEYS)
            _mark(s, place(pole), "ball")
            _mark(s, place(end), "box")
            hand = "手" if part == "elbow" else "腳"
            rows[-side].append((place(end), f"IK {hand} {tag}", colour))
            rows[-side].append((place(pole), f"{word} {tag}", KEYS))
    s.labels(rows[1], x0 + 210, 1, y0 + 150, y0 + 1180)
    s.labels(rows[-1], x0 + 1290 - 210, -1, y0 + 150, y0 + 1180)
    s.text(x0 + 20, y0 + 1246, "方塊＝手腳要到的位置　圓球＝關節要彎的方向（虛線連到關節）", 26, SOFT)


def _dashes(s: Sheet, a: tuple, b: tuple, colour: str) -> None:
    a, b = np.array(a), np.array(b)
    n = max(int(np.linalg.norm(b - a) / 16), 1)
    for i in range(0, n, 2):
        s.draw.line([tuple(a + (b - a) * i / n), tuple(a + (b - a) * min(i + 1, n) / n)], fill=colour, width=4)


def _mark(s: Sheet, p: tuple, kind: str) -> None:
    box = (p[0] - 15, p[1] - 15, p[0] + 15, p[1] + 15)
    if kind == "ball":
        s.draw.ellipse(box, fill=KEYS, outline="white", width=4)
    else:
        s.draw.rectangle(box, outline="white", width=9)
        s.draw.rectangle(box, outline="#E8B400", width=5)


def _tables(s: Sheet, booth: Booth) -> None:
    x, y, w = 1336, 1232, 1036
    s.card(x, y, w, 476, "8 個控制器各管什麼")
    for i, (name, words) in enumerate(WHAT):
        s.text(x + 24, y + 72 + i * 78, name, 28, KEYS if "方向" in name else INK)
        s.text(x + 24, y + 106 + i * 78, words, 25, SOFT)
    y += 494
    s.card(x, y, w, 806, "骨骼清單：22 根規格骨骼 ＋ 3 根額外骨骼 ＝ 25 根")
    plain = ("root、hips、spine、chest、neck、head", "shoulder、upper_arm、forearm、hand（左右各一）", "thigh、shin、foot（左右各一）", "weapon、cape_back")
    for i, (count, words) in enumerate(zip((6, 8, 6, 2), plain)):
        s.text(x + 24, y + 68 + i * 38, f"{count} 根", 26, INK)
        s.text(x + 110, y + 68 + i * 38, words, 26, SOFT)
    for i, (name, words) in enumerate(WHY):
        s.text(x + 24, y + 236 + i * 76, f"＊{name}　{zh(name)}", 28, ADDED)
        s.text(x + 24, y + 270 + i * 76, words, 25, SOFT)
    hand = (62, 12)
    for i, (clip, words) in enumerate((("Aim", "palm_L：顯示張開，藏起握拳"), ("Run", "fist_L：顯示握拳，藏起張開"))):
        booth.pose(key(clip, 0))
        centre = sum(ends("hand_L", booth.posed)) / 2
        im = booth.shoot(f"glove_{clip}", (*hand, tuple(centre), 0.22), 420)
        s.image.paste(fit(im.crop((0, 60, 420, 318)), 440, 270), (x + 24 + i * 500, y + 474))
        s.text(x + 24 + i * 500, y + 756, words, 25, ADDED)


# --- sheet: weights --------------------------------------------------------------------------------
GREY = np.array([0.36, 0.38, 0.42])
RAMP = np.array([[0.04, 0.16, 0.62], [0.90, 0.86, 0.72], [0.92, 0.25, 0.02]])  # parent, half and half, child (linear)
# What hides the uniform. The seam round the collar floats once the cape is gone, so the stitches go too.
BARE = ("R5_Cape", "R5_Clasp", "R5_Pack", "R5_Chest", "R5_Collar", "R5_Gun", "R5_SuitStitches")
# Group: parent bone, child bone, words, view of the rest pose, parts taken off for a free look.
GROUPS = {
    "shoulder": ("chest", "upper_arm", "肩：胸 → 上臂", (30, 14, (0.07, 0, 0.44), 0.36), BARE),
    "elbow": ("upper_arm", "forearm", "肘：上臂 → 前臂", (62, 10, (0.14, 0.02, 0.42), 0.30), BARE),
    "hip": ("hips", "thigh", "髖：骨盆 → 大腿", (35, 6, (0.0, 0, 0.28), 0.40), ("R5_Gun", "R5_Hand", "R5_Fist", "R5_Glove")),
    "knee": ("thigh", "shin", "膝：大腿 → 小腿", (35, 6, (0.0, 0, 0.20), 0.40), ("R5_Gun", "R5_Hand", "R5_Fist", "R5_Glove")),
    "ankle": ("shin", "foot", "踝：小腿 → 腳", (50, 8, (0.0, 0, 0.11), 0.36), ("R5_Gun",)),
    "cape": ("chest", "cape_back", "披肩：胸 → 披肩後片", (145, 24, (0, 0.0, 0.50), 0.44), ("R5_Pack",)),
    "pack": ("chest", "pack", "背包：整個只跟 pack", (145, 12, (0, 0.05, 0.43), 0.44), ()),
    "head": ("neck", "head", "頭盔與臉：整個只跟 head", (35, 6, (0, 0, 0.66), 0.52), ()),
}
WHOLE = {"hips": "#7E57C2", "spine": "#26A69A", "chest": "#3F6FD8", "head": "#E3C98B", "weapon": "#5C6370", "cape_back": "#FF7A1A",
         "pack": "#8D5524", "upper_arm": "#F2C200", "forearm": "#D81B60", "hand": "#8BC34A", "thigh": "#00A3E0", "shin": "#F4511E", "foot": "#3E8E41"}


def group_colours(table: np.ndarray, parent: str, child: str) -> np.ndarray:
    pick = lambda name: sum(table[:, i] for b, i in sk.INDEX.items() if b in (name, f"{name}_L", f"{name}_R"))  # noqa: E731
    a, b = pick(parent), pick(child)
    both = a + b
    t = np.divide(b, both, out=np.zeros_like(b), where=both > 1e-6)
    ramp = np.stack([np.interp(t, (0, 0.5, 1), RAMP[:, c]) for c in range(3)], 1)
    return GREY + (ramp - GREY) * np.minimum(both, 1.0)[:, None]


def weights_sheet(booth: Booth, out: Path) -> None:
    tables = {o.name: shares(o) for o in booth.bound}
    bpy.context.view_layer.material_override = painted_material()
    booth.pose(sk.deltas(sk.rest_body()))
    cell, gap, top = 578, 18, 132
    s = Sheet("R5 權重：每個部位跟著哪根骨骼動", MADE + "。每個點最多受兩根骨骼影響", (4 * (cell + gap) + gap, top + 3 * (cell + 110) + 8))
    whole = np.array([linear(WHOLE.get(b, WHOLE.get(b[:-2], WHOLE["hand"]))) for b in sk.BONES])
    for o in booth.bound:
        paint(o, tables[o.name] @ whole)
    for i, (name, az, words) in enumerate((("front", 0, "全身　正面"), ("side", 90, "全身　左側面"), ("back", 180, "全身　背面"))):
        im = booth.shoot(f"weights_{name}", (az, 5, CENTRE, 0.98))
        s.picture(im, gap + i * (cell + gap), top, cell, cell, words, "顏色混在一起的地方就是兩根骨骼共用")
    _legend(s, gap + 3 * (cell + gap), top, cell, cell + 92)
    for i, (name, (parent, child, words, view, off)) in enumerate(GROUPS.items()):
        booth.show([o for o in booth.bound if not o.name.startswith(off)] if off else booth.bound)
        for o in booth.bound:
            paint(o, group_colours(tables[o.name], parent, child))
        note = {"shoulder": "披肩、背包、胸帶先拿掉", "elbow": "披肩、背包、胸帶先拿掉", "cape": "背包先拿掉；前片另有少量跟上臂",
                "hip": "左右相同；手與槍先拿掉", "knee": "左右相同；手與槍先拿掉"}.get(name, "")
        note = note or ("剛性：沒有混合" if name in ("pack", "head") else "左右相同")
        s.picture(booth.shoot(f"group_{name}", view), gap + i % 4 * (cell + gap), top + (1 + i // 4) * (cell + 110), cell, cell, words, note)
    booth.show(booth.bound)
    bpy.context.view_layer.material_override = None
    s.image.save(out / "rig_02_weights.jpg", quality=93)


def _legend(s: Sheet, x: int, y: int, w: int, h: int) -> None:
    s.card(x, y, w, h, "顏色對照")
    for i, (bone, colour) in enumerate(WHOLE.items()):
        cx, cy = x + 24 + i % 2 * 274, y + 74 + i // 2 * 46
        s.draw.rounded_rectangle((cx, cy, cx + 34, cy + 34), 6, fill=colour)
        s.text(cx + 44, cy + 2, f"{bone} {ZH[bone]}", 24)
    s.text(x + 24, y + 408, "下面兩排只看一個關節：", 26)
    for i in range(w - 48):
        c = [np.interp(i / (w - 49), (0, 0.5, 1), RAMP[:, k]) for k in range(3)]
        c = [round(255 * (v * 12.92 if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055)) for v in c]
        s.draw.line((x + 24 + i, y + 448, x + 24 + i, y + 482), fill=tuple(c))
    s.text(x + 24, y + 488, "全跟上一根", 24, SOFT)
    s.text(x + w // 2, y + 488, "各半", 24, SOFT, "ma")
    s.text(x + w - 24, y + 488, "全跟下一根", 24, SOFT, "ra")
    s.text(x + 24, y + 530, "灰色＝不受這兩根骨骼影響", 24, SOFT)
    s.text(x + 24, y + 572, "root、neck、shoulder 不直接帶動表面，", 24, SOFT)
    s.text(x + 24, y + 602, "它們帶動下一根骨骼。", 24, SOFT)


# --- sheet: bent joints ------------------------------------------------------------------------------
# Name, words, clip, key, bone whose joint is in the middle, shift, view, metres across.
BENDS = (("elbow", "左肘彎 100 度（Run 第 7 格）", "Run", 7, "forearm_L", (0, 0.01, 0.01), (75, 12), 0.33),
         ("knee", "左膝彎 134 度（RunAim 第 11 格）", "RunAim", 11, "shin_L", (0, 0.055, -0.035), (82, 6), 0.36),
         ("thigh", "左大腿抬高 83 度、口袋與腰帶（第 12 格）", "RunAim", 12, "thigh_L", (-0.02, -0.03, -0.01), (34, 6), 0.42),
         ("shoulder", "瞄準時的左肩（Aim）", "Aim", 0, "upper_arm_L", (0.0, -0.01, -0.02), (50, 16), 0.36))


def joints_sheet(booth: Booth, out: Path) -> None:
    cell, gap, top = 640, 18, 132
    s = Sheet("R5 關節近照：彎到最大時的樣子", MADE + "。上排是完整外觀，下排拿掉披肩、背包、胸帶與槍，只看制服", (4 * (cell + gap) + gap, top + 2 * (cell + 80) + 690))
    whole = np.array([linear(WHOLE.get(b, WHOLE.get(b[:-2], WHOLE["hand"]))) for b in sk.BONES])
    for o in booth.bound:
        paint(o, shares(o) @ whole)
    for i, (name, words, clip, frame, bone, shift, (az, el), span) in enumerate(BENDS):
        booth.pose(key(clip, frame))
        view = (az, el, tuple(ends(bone, booth.posed)[0] + shift), span)
        x = gap + i * (cell + gap)
        s.picture(booth.shoot(f"bend_{name}", view), x, top, cell, cell, words)
        booth.show([o for o in booth.bound if not o.name.startswith(BARE)])
        bpy.context.view_layer.material_override = painted_material()
        s.picture(booth.shoot(f"bend_{name}_bare", view), x, top + cell + 80, cell, cell, "同一格、同角度，依骨骼上色")
        bpy.context.view_layer.material_override = None
        booth.show(booth.bound)
    y = top + 2 * (cell + 80)
    booth.pose(key("RunShoot", 4))
    view = (318, 8, tuple(ends("thigh_R", booth.posed)[0] + (0.0, -0.05, 0.04)), 0.34)
    s.picture(booth.shoot("bend_gun", view), gap, y, cell, 600, "右膝抬起時的槍與右口袋（RunShoot 第 4 格）")
    s.card(gap * 2 + cell, y, 3 * cell + 2 * gap, 658, "看圖時請注意")
    for i, line in enumerate(NOTES):
        s.text(gap * 2 + cell + 24, y + 78 + i * 52, line, 29, SOFT if line.startswith("　") else INK)
    s.image.save(out / "rig_03_joints.jpg", quality=93)


NOTES = (
    "・手肘和膝蓋彎到最大時沒有塌陷，也沒有像毛巾一樣被擰細；手肘內側有一個小摺點。",
    "　骨架階段量過：膝蓋彎 129 度時，最窄處是高模重建版的 0.96 倍，所以沒有另加輔助骨骼。",
    "・缺點一：大腿抬到最高時（第三欄），口袋蓋被擠在腰帶下，邊緣會皺，還冒出一小條尖角。",
    "　原因是口袋蓋上緣約八成跟著骨盆、下緣約四成，被拉扯開來。建議低模整個口袋用同一組權重。",
    "・缺點二：RunAim、RunAimKick、RunShoot 裡，右膝抬起的幾格握把會切進右腿口袋。",
    "　左邊是其中一格，外面看不太出來，但檢查程式量得到。低模打算把口袋做扁來改善。",
    "・大腿抬高時，高模的口袋會順著大腿往下滑；綁骨架的口袋不會滑，只會跟著大腿轉。",
    "　這是和高模差距最大的地方，數字寫在「靜態姿勢比較」那一張。",
    "・披肩左前片有一部分權重跟著左上臂，所以左手往前伸時，披肩會跟著撐起一點。",
    "・頭盔與臉、背包、腰帶、槍都是整塊不變形，任何動作都不會壓扁。",
)


# --- sheet: static poses -------------------------------------------------------------------------------
POSE_NAMES = {"a_pose": "A-pose", "hold": "雙手持槍", "shoot": "站立射擊", "run_hold": "跑步持槍", "run_shoot": "跑步射擊"}
PART_NAMES = {"suit": "制服", "pockets": "口袋", "cape": "披肩", "boots": "靴子", "trouser cuffs": "褲管反摺", "gloves": "手套",
              "glove cuffs": "手套反摺", "chest straps": "胸帶", "belt and pack": "腰帶與背包", "gun": "槍", "head": "頭"}
HEAT = np.array([[0.10, 0.16, 0.30], [0.10, 0.50, 0.45], [0.95, 0.65, 0.05], [0.85, 0.05, 0.02]])
HEAT_AT = (0.0, 5.0, 15.0, 40.0)  # millimetres


def poses_sheet(booth: Booth, out: Path) -> None:
    cell, gap, top, lead = 470, 14, 132, 150
    s = Sheet("R5 靜態姿勢比較：高模產生器與骨架綁定", MADE + "。同鏡頭、同燈光；上排是核准過的靜態姿勢，下排是同一姿勢改用骨架擺出來",
              (lead + 5 * (cell + gap) + gap, top + 5 * (cell + gap) + 60 + 13 * 44 + 190))
    result = {}
    for i, name in enumerate(check.STATIC):
        x = lead + gap + i * (cell + gap)
        s.text(x + cell / 2, top - 4, POSE_NAMES[name], 34, INK, "ma")
        views = {"q": (-38, 6, (0, 0, 0.435), 0.96), "b": (145, 8, (0, 0, 0.435), 0.96)}
        result[name] = _pose_pictures(booth, name, views)
        for row, part in enumerate(("q_made", "q_skin", "b_made", "b_skin", "q_heat")):
            im = booth.picture(f"pose_{name}_{part}")
            s.image.paste(fit(im, cell, cell), (x, top + 44 + row * (cell + gap)))
    for row, words in enumerate(("高模\n產生器", "骨架\n綁定", "高模\n產生器", "骨架\n綁定", "差距\n分布")):
        s.draw.multiline_text((lead / 2 + 6, top + 44 + row * (cell + gap) + cell / 2), words, fill=INK, font=s.font(34), anchor="mm", align="center")
    _pose_table(s, result, top + 5 * (cell + gap) + 62, lead + gap, cell + gap)
    (out / "rig_04_poses.json").write_text(json.dumps(result, indent=1))
    s.image.save(out / "rig_04_poses.jpg", quality=93)


def _pose_pictures(booth: Booth, name: str, views: dict) -> dict:
    """The generator's model, the skinned one and the skinned one coloured by its distance; returns the distances."""
    before = set(bpy.data.objects)
    booth.show([])
    made = r5_main.build(poses.POSES[name], r5_main.materials(False, booth.parts), None, True)
    extra = set(bpy.data.objects) - before
    bpy.context.view_layer.update()
    for tag, view in views.items():
        booth.shoot(f"pose_{name}_{tag}_made", view)
    graph = bpy.context.evaluated_depsgraph_get()
    truth = {o.name.split(".")[0]: check.points(o, graph) for o in made}
    for obj in extra:
        bpy.data.objects.remove(obj, do_unlink=True)
    errors = check.compare(name, booth.arm, booth.bound, truth)
    glove = "R5_Palm_L" if 1 in solve(poses.POSES[name]).grips else "R5_Fist_L"
    names = {o: "R5_Hand_L" if o.name == glove else o.name for o in booth.bound}
    seen = [o for o in booth.bound if names[o] in truth]  # the A-pose carries no gun
    booth.show(seen)
    for tag, view in views.items():
        booth.shoot(f"pose_{name}_{tag}_skin", view)
    booth.show([])
    copies = [_heat(o, truth[names[o]]) for o in seen]
    bpy.context.view_layer.material_override = painted_material()
    booth.shoot(f"pose_{name}_q_heat", views["q"])
    bpy.context.view_layer.material_override = None
    for obj in copies:
        bpy.data.objects.remove(obj, do_unlink=True)
    booth.show(booth.bound)
    return errors


def _heat(obj, truth: np.ndarray):
    """A frozen copy of the posed object, coloured by how far each vertex is from the generator's."""
    graph = bpy.context.evaluated_depsgraph_get()
    apart = np.linalg.norm(check.points(obj, graph) - truth, axis=1) * 1000.0
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    copy = bpy.data.objects.new("heat", mesh)
    copy.matrix_world = obj.matrix_world.copy()
    bpy.context.scene.collection.objects.link(copy)
    paint(copy, np.stack([np.interp(apart, HEAT_AT, HEAT[:, c]) for c in range(3)], 1))
    return copy


def _pose_table(s: Sheet, result: dict, y: float, x0: float, step: float) -> None:
    s.card(14, int(y), s.image.width - 28, 13 * 44 + 180)
    s.text(34, y + 14, "同一個頂點差多遠：平均 / 最大，毫米（士兵高 874 毫米）。紅字＝超過原訂目標（平均或最大）", 30)
    for r, (group, words) in enumerate(PART_NAMES.items()):
        yy = y + 66 + r * 44
        if r % 2 == 0:
            s.draw.rectangle((24, yy - 3, s.image.width - 24, yy + 41), fill="#F4F2EE")
        s.text(34, yy, words, 28)
        for i, pose in enumerate(result):
            e = result[pose].get(group)
            _, mean, most = check.GROUPS[group]
            over = e and (e["same_mean"] > mean or e["same_max"] > most)
            s.text(x0 + (i + 0.5) * step, yy, f"{e['same_mean']:.1f} / {e['same_max']:.0f}" if e else "無", 28, "#C22A1E" if over else INK, "ma")
    yy = y + 66 + len(PART_NAMES) * 44
    s.text(34, yy + 2, "制服外形", 28)
    for i, pose in enumerate(result):
        e = result[pose]["suit"]
        s.text(x0 + (i + 0.5) * step, yy + 2, f"{e['shape_mean']:.1f} / {e['shape_max']:.0f}", 28, INK, "ma")
    s.text(34, yy + 50, "「制服外形」是到高模表面最近點的距離：平均只差 1.9 到 2.5 毫米，表示大部分差距是布料沿著身體滑動，不是輪廓變了。", 27, SOFT)
    s.text(34, yy + 88, "A-pose 的手套數字大，是因為綁定時右手已握著槍、左手是握拳手套；高模的 A-pose 是放鬆的空手。", 27, SOFT)
    s.text(34, yy + 126, "差距分布的顏色：灰藍 0、綠 5、橘 15、紅 40 毫米以上。", 27, SOFT)


SHEETS = {"bones": bones_sheet, "weights": weights_sheet, "joints": joints_sheet, "poses": poses_sheet}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sheets", default=",".join(SHEETS))
    ap.add_argument("--samples", type=int, default=24)
    ap.add_argument("--threads", type=int, default=0)
    a = ap.parse_args()
    out = Path(a.out).resolve()
    booth = Booth(a.blend, out, a.samples, a.threads)
    for name in a.sheets.split(","):
        SHEETS[name](booth, out)
        print("wrote sheet", name, flush=True)


if __name__ == "__main__":
    main()
