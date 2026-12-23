"""Lays the final renders out as the numbered R5 sheets 01-13 and 26 in deliver5/images.

  python compose5.py [--src final5]      # army sheets 14-25 come from army_sheets.py
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
REF = HERE.parents[2] / "docs" / "art" / "reference" / "r3"
FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
INK, SOFT, PAPER, CARD = "#1D2433", "#5B6475", "#F4F2EE", "#FFFFFF"
SRC = "R5 為 Blender Cycles 對實際 3D 模型的算圖"
D = HERE / "deliver5" / "images"


def font(size: int):
    return ImageFont.truetype(FONT, size)


def fit(im: Image.Image, w: int, h: int, edge: bool = False) -> Image.Image:
    im = im.convert("RGB")
    s = min(w / im.width, h / im.height)
    im = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
    if edge:  # carry the studio floor's own edge colours on, so the card shows no seam
        x, y = w - im.width, h - im.height
        return Image.fromarray(np.pad(np.asarray(im), ((y // 2, y - y // 2), (x // 2, x - x // 2), (0, 0)), "edge"))
    card = Image.new("RGB", (w, h), im.getpixel((2, 2)))
    card.paste(im, ((w - im.width) // 2, (h - im.height) // 2))
    return card


def sheet(name: str, title: str, cells: list, cols: int, cell=(900, 900), note: str = SRC) -> None:
    """cells: (picture or path, caption). Captions stay readable on a phone."""
    gap, cap, head = 18, 64, 128
    rows = -(-len(cells) // cols)
    w, h = cell
    img = Image.new("RGB", (cols * (w + gap) + gap, head + rows * (h + cap + gap) + gap), PAPER)
    d = ImageDraw.Draw(img)
    d.text((gap + 4, 18), title, fill=INK, font=font(46))
    d.text((gap + 4, 78), note, fill=SOFT, font=font(28))
    for k, (im, label) in enumerate(cells):
        x, y = gap + (k % cols) * (w + gap), head + (k // cols) * (h + cap + gap)
        im = Image.open(im) if isinstance(im, (str, Path)) else im
        d.rectangle((x, y, x + w, y + h + cap), fill=CARD)
        img.paste(fit(im, w, h, "參考圖" not in label and "概念圖 " not in label), (x, y))
        d.text((x + 16, y + h + 14), label, fill=INK, font=font(34))
    img.save(D / name, quality=92)
    print("wrote", name, img.size)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="final5")
    f = HERE / ap.parse_args().src
    D.mkdir(parents=True, exist_ok=True)
    p = lambda n: f / f"{n}.png"  # noqa: E731
    for n, (view, label) in enumerate((("front", "正面"), ("back", "背面"), ("side", "側面"), ("q45", "前方45度"), ("back45", "後方45度")), 1):
        en = ("front", "back", "side", "front45", "back45")[n - 1]
        Image.open(p(f"a_pose_{view}")).convert("RGB").save(D / f"{n:02d}_full_{en}.jpg", quality=95)
    turn = Image.open(REF / "infantry-turnaround.jpg")
    k = turn.width / 2278
    box = lambda *b: turn.crop([round(v * k) for v in b])  # noqa: E731
    refs = [box(0, 20, 770, 1270), box(790, 20, 1500, 1270), box(1510, 20, 2276, 1270)]
    cut = lambda n, a=0.18, b=0.82: (lambda i: i.crop((int(i.width * a), 0, int(i.width * b), i.height)))(Image.open(p(n)))  # noqa: E731
    sheet("06_a_pose_three_views_vs_reference.jpg", "06 無武器 A-pose 三視圖（上：參考圖，下：R5）",
          [(r, t) for r, t in zip(refs, ("參考圖 正面", "參考圖 側面", "參考圖 背面"))]
          + [(cut(f"a_pose_{v}"), f"R5 {t}") for v, t in (("front", "正面"), ("side", "側面"), ("back", "背面"))],
          3, (760, 1160), SRC + "，上排為使用者提供的參考圖")
    names = {"front": "正面", "q45r": "右前方", "q45": "左前方", "sideL": "左側", "back45": "後方45度", "back": "正後方"}
    for file, title, pose, views in (("07_hold.jpg", "07 雙手持槍", "hold", ("front", "q45r", "sideL", "back45")),
                                     ("08_run_hold.jpg", "08 跑步持槍", "run_hold", ("q45r", "sideL", "back", "back45")),
                                     ("09_run_shoot.jpg", "09 跑步射擊（下排：站立射擊）", "run_shoot", ("q45r", "sideL", "back", "back45"))):
        cells = [(p(f"{pose}_{v}"), names[v]) for v in views]
        if pose == "run_shoot":
            cells += [(p(f"shoot_{v}"), "站立射擊 " + names[v]) for v in ("front", "q45r", "sideL", "back45")]
        sheet(file, title, cells, 4 if len(cells) > 4 else 2)
    con = Image.open(REF / "infantry-concept.jpg")
    c = [con.crop(b) for b in ((8, 25, 192, 345), (196, 25, 362, 345), (18, 350, 270, 715))]
    sheet("10_concept_vs_R5.jpg", "10 原始概念圖與 R5 全身比較（上：概念圖，下：R5）",
          list(zip(c, ("概念圖 持槍正面", "概念圖 持槍背面", "概念圖 跑步背面")))
          + [(cut("hold_c_front", .16, .84), "R5 同角度"), (cut("hold_c_back", .16, .84), "R5 鏡像角度（見上方說明）"), (cut("run_hold_c_run", .1, .9), "R5 同角度")],
          3, (800, 1000), SRC + "，概念圖解析度較低。概念圖背面的槍口方向與其正面圖相反，故中欄用鏡像角度")
    sheet("11_R4B_vs_R5_bust.jpg", "11 R4B 與 R5 半身比較（上：R4B，下：R5，同一套燈光與鏡頭）",
          [(p(f"{t}_bust_{v}"), f"{t} {n}") for t in ("R4B", "R5") for v, n in (("front", "正面"), ("q45", "前方45度"), ("side", "側面"), ("back", "背面"))], 4)
    sheet("12_cape_R4A_R4B_R5.jpg", "12 披肩比較：R4A、R4B、R5（同一套燈光與鏡頭）",
          [(p(f"{t}_cape_{v}"), f"{t} {n}") for t in ("R4A", "R4B", "R5") for v, n in (("front", "正面"), ("side", "側面"), ("back", "背面"), ("back45", "後方45度"))], 4, (760, 760))
    sheet("13_weapon.jpg", "13 武器獨立多視角",
          [(box(890, 1270, 1380, 1600), "參考圖"), (p("gun_right"), "R5 右側（與參考圖同向）"), (p("gun_left"), "左側"), (p("gun_front45"), "前方45度"),
           (p("gun_back45"), "後方45度"), (p("gun_front"), "槍口"), (p("gun_top"), "俯視")], 4, (760, 620))
    sheet("27_clay.jpg", "27 補充：素模（只看造型，不受顏色影響）", [(p(f"clay_{v}"), t) for v, t in (("front", "正面"), ("side", "側面"), ("back", "背面"))], 3)
    sheet("28_close_ups.jpg", "28 補充：材質與細節近照",
          [(p("R5_face_front"), "臉部"), (p("R5_torso_front"), "胸前皮帶與腰帶"), (p("R5_pack_back"), "背包"), (p("R5_legs_q45"), "褲管與靴子")], 2)
    hero = Image.open(p("poster")).convert("RGB")
    hero = hero.crop((0, round(hero.height * 0.1), hero.width, hero.height))  # empty wall above the helmets
    s = 1800 / hero.width
    hero = hero.resize((1800, round(hero.height * s)), Image.LANCZOS)
    img = Image.new("RGB", (1800, hero.height + 210), hero.getpixel((3, 3)))
    img.paste(hero, (0, 210))
    d = ImageDraw.Draw(img)
    d.text((900, 50), "BATTLE EVOLUTION", fill="#1B3FA0", font=font(92), anchor="mt")
    d.text((900, 160), "普通步兵　R5 完整角色", fill=SOFT, font=font(44), anchor="mt")
    img.save(D / "26_poster.jpg", quality=94)
    print("wrote poster", img.size)


if __name__ == "__main__":
    main()
