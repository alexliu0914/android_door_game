"""Labelled comparison sheets of the shots army_plan.py rendered, laid out for a phone screen.

  python army_sheets.py                          # every sheet, into out/army/sheets
  python army_sheets.py --sets pitch,shown
  python army_sheets.py --deliver FOLDER         # the user's list: 14_... to 25_..., nothing else
  python army_sheets.py --draft --out FOLDER     # layout test: missing or unfinished pictures allowed, marked as such

Two columns and large type, so a sheet reads at the width of a phone. All other numbers stay in the
JSON beside each picture. Nothing is written unless every picture of every requested sheet exists and
was made with the current scene code, soldiers and candidates; a sheet therefore never mixes builds.
Sheets already in out/army/sheets move to out/army/sheets_old first.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import time
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

import army_candidates as cand
import army_math as am
import army_plan as plan

FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
INK, SOFT, PAPER, CARD, NOTE = "#1D2433", "#434B5E", "#F4F2EE", "#FFFFFF", "#A8321C"
REFERENCE = Path(__file__).resolve().parents[3] / "docs" / "art" / "reference" / "r3" / "infantry-concept.jpg"
PANELS = {"30": (372, 6, 715, 716), "150": (721, 6, 1042, 716)}
COL, PAD, GAP, TEXT, LINE = 700, 24, 30, 38, 52
FULL = 2 * COL + GAP
SEEN = "百分比：士兵擠在隊伍裡，和單獨站著相比還看得到多少。"
TALL = "士兵高以 1080 寬的手機計算。"
OFFLINE = "電腦算圖，不是遊戲截圖；圖裡沒有遊戲介面。"
# sheet: (shot sets it needs, title, subtitle)
SHEETS = {
    "counts_small": (("counts",), "遊戲相機：1、10、30 人", "現在的鏡頭、大小和間距，每個人都畫。" + SEEN),
    "counts_large": (("counts",), "遊戲相機：100、300 人", "現在的鏡頭、大小和間距，每個人都畫。" + SEEN),
    "pitch": (("pitch",), "四種俯角", "300 人全部畫出，只改俯角。" + SEEN),
    "scale": (("scale",), "四種大小", "300 人全部畫出，俯角 32°，只改士兵大小。" + SEEN),
    "spacing": (("spacing", "spacing30"), "三種間距", "左邊 300 人，右邊 30 人，全部畫出。只改畫面上的間距，碰撞位置不變。超出車道的人會照遊戲規則擠回牆邊。"),
    "shown": (("shown",), "少畫幾個士兵", "真實都是 300 人，只畫一部分代表。" + SEEN),
    "shown100": (("shown100",), "100 人要畫幾個", "真實都是 100 人。" + SEEN),
    "candidates": (("candidates", "candidates_game"), "最好的三種組合", "真實 300 人。最下面一格是放進現在的遊戲場景。" + SEEN),
    "candidates100": (("candidates100",), "三種組合，100 人", "真實 100 人。" + SEEN),
    "candidates_game": (("candidates_game",), "放進現在的遊戲場景", "真實 300 人，現在的車道、光線，士兵沒有影子。"),
    "env": (("env",), "現在的車道和展示車道", "左邊是現在的遊戲場景，右邊是展示場景。組合都是 {best}。"),
    "concept": (("concept",), "概念圖和 R5 遊戲構圖", "遊戲構圖用 {best}。士兵和站法不同，只比構圖。"),
    "beyond": (("beyond",), "再放大會怎樣", "×1.25 超出指定範圍，僅供參考。"),
    "phone": (("phone",), "手機比例預覽", "組合 {best}。" + OFFLINE),
}
DELIVER = {"counts_small": "14_game_camera_1_10_30", "counts_large": "15_game_camera_100_300", "pitch": "16_pitch_32_40_48_55", "scale": "17_scale_080_085_090_100",
           "spacing": "18_spacing_100_115_130", "shown": "19_drawn_300_200_150_100_75", "candidates": "20_best_three", "env": "21_current_and_showcase_lane", "concept": "22_concept_and_r5"}
DELIVER_PHONE = {"30": "23_phone_30", "100": "24_phone_100", "300": "25_phone_300", "300 tall": "25_phone_300_1080x2316"}


def font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT, size)


def wrap(text: str, f: ImageFont.FreeTypeFont, width: int) -> list[str]:
    """Breaks Chinese text anywhere, but keeps numbers with their units, words whole, and brackets and
    punctuation where they belong."""
    text = re.sub(r"([\d%°]) (m|px|人|公分|個)", "\\1~\\2", text)
    plain = lambda ch: ch.isascii() and ch != " " or ch in "°×"  # noqa: E731
    tokens: list[str] = []
    for ch in text:
        last = tokens[-1][-1] if tokens else " "
        if last in "（「" or ch in "，。、；：）」%" or last == "~" or plain(ch) and plain(last):
            if tokens:
                tokens[-1] += ch
                continue
        tokens.append(ch)
    out, line = [], ""
    for t in tokens:
        if line and f.getlength(line + t) > width:
            out.append(line)
            line = t.lstrip()
        else:
            line += t
    return [x.replace("~", " ") for x in out + ([line] if line.strip() else [])]


def pct(v: float) -> str:
    return f"{v * 100:.0f}%"


# --- what a cell says ------------------------------------------------------------------------
def tall(data: dict) -> str:
    return f"士兵高 {data['screen_height']['middle']['height_px'] * 1080 / data['shot']['size'][0]:.0f} px"


def scanned(shot: dict) -> dict | None:
    """The scan's row for a shot. Sharper pictures measure 1-3 points higher, so every sheet quotes the 720 px scan."""
    rows = json.loads((Path(__file__).parent / "out/army/scan.json").read_text())["rows"]
    want = (shot["soldiers"], shot["pitch"], shot["drawn"], shot["model_scale"], round(shot["spacing_factor"], 2))
    return next((r for r in rows if (r["count"], r["pitch"], r["drawn"], r["scale"], round(r["spacing"], 2)) == want), None)


def seen(data: dict) -> str:
    v = data["visibility"]
    row = scanned(data["shot"]) if data["shot"]["size"][0] != 720 and not data["shot"]["concept"] else None
    if row:
        return f"身體 {pct(row['visible_mean'])}，披肩 {pct(row['cape_visible'])}，褲子 {pct(row['legs_visible'])}"
    return f"身體 {pct(v['visible_share']['mean'])}，披肩 {pct(v['parts']['cape']['visible_share'])}，褲子 {pct(v['parts']['trousers']['visible_share'])}"


def people(s: dict) -> str:
    return f"真實 {s['count']} 人，畫 {s['shown'] or s['count']} 人"


def kept(data: dict) -> list[str]:
    """How a representative army follows the real one."""
    f, n = data["formation"], data["real_to_nearest_drawn"]
    return [f"前排寬 {f['front_row_drawn'][1]:.1f} m（真實 {f['front_row_real'][1]:.1f}）", f"真人離最近的士兵：平均 {n['mean']:.2f} m，最遠 {n['max']:.2f} m"]


def lines(key: str, s: dict, data: dict) -> list[str]:
    if key == "spacing":
        own = data["formation"].get("drawn_to_own_real", {"mean": 0, "max": 0})
        over = am.overflow(s["count"], s["shown"], s["spacing_factor"])
        out = [tall(data), seen(data), f"離自己的碰撞點：平均 {own['mean']:.2f}，最遠 {own['max']:.2f} m" if own["max"] else "站在自己的碰撞點上"]
        for where, o in (("車道中央", over["centre"]), ("靠牆", over["wall"])):
            out.append(f"{where}：{o['pushed_in_drawn']} 人超出，最多 {o['overflow_drawn_m']:.2f} m" if o["pushed_in_drawn"] else f"{where}：不超出")
        return out
    if key in ("shown", "shown100"):
        return [seen(data)] + (kept(data) if s["shown"] else ["每個人都畫"])
    settings = f"俯角 {s['pitch']}°，大小 ×{s['scale']:.2f}"
    if key in ("counts_small", "counts_large"):
        return [tall(data), seen(data)]
    if key in ("pitch", "scale"):
        return [tall(data), seen(data)]
    out = [settings, people(s)]
    if s["spacing_factor"] != 1:
        out.append(f"間距 ×{s['spacing_factor']:.2f}")
    return out + [tall(data), seen(data)]


# --- pictures --------------------------------------------------------------------------------
CLOSE_UP = 0.24  # share of the picture's width; the same for every shot, so sizes compare


def fitted(im: Image.Image, height: int = 0) -> Image.Image:
    """As wide as the column, or lower than that when the height is given."""
    k = min(COL / im.width, (height or 9999) / im.height)
    return im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)


def crop(im: Image.Image, data: dict, share: float, height: int) -> Image.Image:
    """The middle of the army, `share` of the picture wide, magnified alike in every cell."""
    s = data["shot"]
    cam = am.Camera(im.size, s["pitch"])
    cam.pull = data["camera"]["pull"]
    xz = data["formation"]
    middle = max(min(xz["squad_x"], am.LANE_HALF), -am.LANE_HALF)
    cx, cy = cam.project([(middle, 0.4 * s["model_scale"], xz["real_depth"] / 2)])[0, :2]
    w = share * im.width
    h = w * height / COL
    x0, y0 = min(max(cx - w / 2, 0), im.width - w), min(max(cy - h / 2, 0), im.height - h)
    return im.resize((COL, height), Image.LANCZOS, box=(x0, y0, x0 + w, y0 + h))


def label(im: Image.Image, text: str) -> Image.Image:
    im, f = im.convert("RGB"), font(34)
    d = ImageDraw.Draw(im)
    d.rectangle((0, im.height - 54, f.getlength(text) + 32, im.height), fill=INK)
    d.text((16, im.height - 48), text, font=f, fill="#FFFFFF")
    return im


def phone_picture(s: dict, draft: bool) -> Image.Image:
    """The picture at its true size with a thin strip in the sky saying what it is."""
    im = picture(s, draft)
    d = ImageDraw.Draw(im, "RGBA")
    d.rectangle((0, 0, im.width, 116), fill=(29, 36, 51, 190))
    d.text((28, 10), "電腦算圖，不是手機截圖，沒有遊戲介面", font=font(36), fill="#FFFFFF")
    d.text((28, 60), f"真實 {s['count']} 人，畫 {s['shown'] or s['count']} 人", font=font(36), fill="#FFD98A")
    return im


def picture(s: dict, draft: bool) -> Image.Image:
    if draft and not plan.path(s).exists():
        w, h = s["size"], round(s["size"] * (16 / 9 if s["aspect"] == "9:16" else 2316 / 1080))
        im = Image.new("RGB", (w, h), "#C9CCD3")
        ImageDraw.Draw(im).text((w * 0.2, h * 0.45), "尚未算圖", font=font(w // 8), fill=INK)
        return im
    return Image.open(plan.path(s)).convert("RGB")


# --- sheets ----------------------------------------------------------------------------------
class Cell:
    def __init__(self, pictures: list[Image.Image], head: str, body: list[str], note: str = "") -> None:
        self.pictures, self.head = pictures, head
        self.lines = [w for line in body for w in wrap(line, font(TEXT), COL - 28)]
        self.note = wrap(note, font(TEXT), COL - 28) if note else []

    @property
    def height(self) -> int:
        return sum(p.height + 10 for p in self.pictures) + 82 + LINE * (len(self.lines) + len(self.note)) + 20

    def paste(self, canvas: Image.Image, x: int, y: int, height: int) -> None:
        d = ImageDraw.Draw(canvas)
        d.rounded_rectangle((x - 8, y - 8, x + COL + 8, y + height), 14, fill=CARD)
        for p in self.pictures:
            canvas.paste(p, (x + (COL - p.width) // 2, y))
            y += p.height + 10
        d.text((x + 14, y + 6), self.head, font=font(54), fill=INK)
        y += 82
        for block, colour in ((self.lines, SOFT), (self.note, NOTE)):
            for line in block:
                d.text((x + 14, y), line, font=font(TEXT), fill=colour)
                y += LINE


class Block:
    """A card across both columns: a heading and paragraphs of (text, colour)."""

    def __init__(self, head: str, paragraphs: list[tuple[str, str]]) -> None:
        self.head = head
        self.body = [(w, colour, i == 0) for text, colour in paragraphs for i, w in enumerate(wrap(text, font(TEXT), FULL - 40))]

    @property
    def height(self) -> int:
        return 96 + LINE * len(self.body) + 12 * sum(first for _, _, first in self.body) + 14

    def paste(self, canvas: Image.Image, x: int, y: int) -> None:
        d = ImageDraw.Draw(canvas)
        d.rounded_rectangle((x - 8, y - 8, x + FULL + 8, y + self.height), 14, fill=CARD)
        d.text((x + 14, y + 8), self.head, font=font(54), fill=INK)
        y += 84
        for text, colour, first in self.body:
            y += 12 if first else 0
            d.text((x + 14, y), text, font=font(TEXT), fill=colour)
            y += LINE


class Table:
    def __init__(self, rows: list[tuple], xs: tuple, marked: dict[int, str] = {}) -> None:
        self.rows, self.xs, self.marked = rows, xs, marked

    @property
    def height(self) -> int:
        return 30 + 62 * len(self.rows)

    def paste(self, canvas: Image.Image, x: int, y: int) -> None:
        d = ImageDraw.Draw(canvas)
        d.rounded_rectangle((x - 8, y - 8, x + FULL + 8, y + self.height), 14, fill=CARD)
        for i, line in enumerate(self.rows):
            top = y + 14 + 62 * i
            if i in self.marked:
                d.rectangle((x, top - 6, x + FULL, top + 54), fill=self.marked[i])
            for dx, cell in zip(self.xs, line):
                d.text((x + dx, top), cell, font=font(40), fill=INK if i == 0 or dx == self.xs[0] else SOFT)


def compose(key: str, cells: list[Cell], cards: list = (), draft: bool = False) -> Image.Image:
    _, title, sub = SHEETS.get(key, ((), "哪種組合看得最清楚", "真實 300 人，大小 ×1.00。" + SEEN))
    subs = wrap(("測試版面，不是成品。" if draft else "") + sub.replace("{best}", cand.BEST), font(40), FULL)
    rows = [cells[i:i + 2] for i in range(0, len(cells), 2)]
    top = 118 + 54 * len(subs) + 24
    height = top + sum(max(c.height for c in r) + GAP for r in rows) + sum(c.height + GAP for c in cards) + 50
    canvas = Image.new("RGB", (FULL + 2 * PAD, height), PAPER)
    d = ImageDraw.Draw(canvas)
    d.text((PAD, 20), title, font=font(74), fill=INK)
    for i, line in enumerate(subs):
        d.text((PAD, 116 + 54 * i), line, font=font(40), fill=NOTE if draft or key == "beyond" else SOFT)
    y = top
    for row in rows:
        h = max(c.height for c in row)
        for i, c in enumerate(row):
            c.paste(canvas, PAD + i * (COL + GAP), y, h)
        y += h + GAP
    for c in cards:
        c.paste(canvas, PAD, y)
        y += c.height + GAP
    d.text((PAD, y - 4), f"電腦算圖，不是遊戲截圖｜版本 {stamp()}", font=font(28), fill="#7A8194")
    return canvas


def stamp() -> str:
    b = plan.current_build()
    return f"{cand.VERSION}-{b['scene']}-{b['soldiers']}"


def words() -> dict:
    return json.loads(cand.FILE.read_text())


def risk_cards(w: dict) -> list[Block]:
    risks = [p for r in w["風險"] for p in ((f"{r['title']}：{r['text']}", INK), (f"做法：{r['answer']}", SOFT))]
    return [Block(f"為什麼選 {w['best']}", [(w[k], INK) for k in ("pitch_why", "count_why", "drawn_why", "scale_why", "spacing_why", "small_army_why")]),
            Block("人數規則", [(w["rule"]["text"], INK), (w["rule"]["spacing_text"], INK), (w["stability"]["text"], INK)]),
            Block(f"{w['best']} 的代價", [("・" + c, INK) for c in w["costs"]]),
            Block("風險", risks), Block("需要手機測試", [("・" + t, INK) for t in w["需要手機測試"]])]


def rule_table(w: dict) -> Table:
    rows = [("真實", "畫幾人", "間距", "身體", "披肩", "褲子")]
    rows += [(f"{n} 人", str(t["drawn"]), f"×{t['spacing']:.2f}", pct(t["visible_mean"]), pct(t["cape_visible"]), pct(t["legs_visible"])) for n, t in w["rule"]["tested"].items()]
    return Table(rows, (14, 260, 510, 760, 980, 1200))


def concept_table() -> Table:
    import army_concept

    r = army_concept.report()
    pic, now, best = r["concept"]["panels"], r["game_today"], r["game_best"]
    high = lambda d: f"{d['height_px_at_1080_wide'][1]} px"  # noqa: E731
    gap = lambda d: f"{d['spacing']['nearest_neighbour_body_widths']:.1f} 個身寬"  # noqa: E731
    share = lambda d: pct(d["lane_width_share_of_frame_at_front_row"])  # noqa: E731
    size = r["lane_width_in_soldier_heights"]
    rows = [("1080 寬手機", "概念圖", f"R5（{cand.BEST}）", "現在遊戲")]
    ours = lambda n, drawn, spacing: f"{scanned({'soldiers': n, 'pitch': 32, 'drawn': drawn, 'model_scale': 1.0, 'spacing_factor': spacing})['height_px_1080']:.0f} px"  # noqa: E731
    rows += [("30 人，士兵高", high(pic["30"]), ours(30, 30, 1.3), ours(30, 30, 1.0)), ("150 人，士兵高", high(pic["150"]), ours(150, 83, 1.0), ours(150, 83, 1.0))]  # same camera and place, however many are drawn
    rows += [(f"{n} 人，離鄰居", gap(pic[n]), gap(best[n]), gap(now[n])) for n in ("30", "150")]
    rows += [("前排車道占畫面寬", pct(r["concept"]["lane_width_share_of_frame_at_front_row_30"]), share(best["30"]), share(now["30"])),
             ("車道寬等於", f"{size['front_row']:.0f} 個士兵高", f"{size['today']:.0f} 個士兵高", f"{size['today']:.0f} 個士兵高")]
    return Table(rows, (14, 470, 800, 1120))


def concept_cells(shots: dict) -> list[Cell]:
    import army_concept

    painting = Image.open(REFERENCE).convert("RGB")
    counted = {n: d["soldiers_counted_in_panel"] for n, d in army_concept.report()["concept"]["panels"].items()}
    cells = []
    for n in ("30", "150"):
        s, data, im = shots[f"game {n}"]
        cells.append(Cell([fitted(painting.crop(PANELS[n]), 1240)], f"概念圖 {n} 人", ["使用者提供的參考圖", f"畫裡數到約 {counted[n]} 人"]))
        cells.append(Cell([fitted(im, 1240)], f"R5 遊戲構圖 {n} 人", lines("concept", s, data) if data else []))
    for n in ("30", "150"):
        s, data, im = shots[f"concept {n}"]
        cells.append(Cell([fitted(im, 1240)], f"R5 仿概念圖 {n} 人", [tall(data), seen(data)] if data else [], "照概念圖擺的鏡頭和站位，不是遊戲相機"))
    return cells


def cells_for(key: str, shots: dict[str, dict], draft: bool) -> list[Cell]:
    if key == "concept":
        return concept_cells(shots["concept"])
    main = shots[SHEETS[key][0][0]]
    order = list(main)
    if key == "counts_small":
        order = ["1", "10", "30"]
    elif key == "counts_large":
        order = ["100", "300"]
    todo = [(k, main[k], None) for k in order]
    if key == "spacing":  # 300 men on the left, 30 on the right
        todo = [x for k in order for x in ((k, main[k], None), (k, shots["spacing30"][k], None))]
    if key == "candidates":
        todo = [(k, main[k], shots["candidates_game"].get(k)) for k in order]
    out = []
    for k, (s, data, im), game in todo:
        note, name = "", k.split()[0]
        head = {"counts_small": f"{k} 人", "counts_large": f"{k} 人", "pitch": f"俯角 {k}°", "scale": f"大小 ×{k}", "spacing": f"{s['count']} 人，×{k}",
                "shown": f"畫 {k} 人", "shown100": f"畫 {k} 人", "env": f"{'現在的車道' if k[0] == 'A' else '展示車道'} {s['count']} 人",
                "phone": f"{s['count']} 人" + ("（長螢幕）" if s["aspect"] == "phone" else "")}.get(key, "")
        if name == "now":
            head = "現在的做法"
        elif name in cand.CHOICES:
            head = f"{name} {cand.CHOICES[name]['title']}"
            note = words()[name]["why_short"] if key.startswith("candidates") and k == name else ""
        elif k == "beyond":
            head, note = "×1.25，畫 100 人", "超出本輪指定範圍，僅供參考"
        if key == "shown" and k == "120":
            note = "額外測試，不在指定的五種裡"
        if key == "shown100" and s["shown"] == am.drawn_count(100, cand.CHOICES[cand.BEST]["at_300"]):
            note = f"{cand.BEST} 用這個人數"
        wall = k.endswith("wall")
        body = lines(key, s, data) if data else []
        if wall:
            head += "，靠牆"
            f = data and data["formation"]
            body = [people(s), f"{f['pushed_in_drawn']} 人擠在牆邊，{f['inside_another_drawn']} 人和別人重疊"] if data else []
        # At the wall the whole lane's width matters, not one soldier's detail.
        pictures = [crop(im, data, 1.0, 620)] if wall and data else [fitted(im, 1500 if key == "phone" else 1244)]
        if data:
            pictures.append(crop(im, data, 0.4 if wall else CLOSE_UP, 470))
        if game and game[1]:
            pictures.append(label(crop(game[2], game[1], 0.72, 560), "現在的遊戲場景"))
        out.append(Cell(pictures, head, body, note))
    return out


def load(keys: list[str], draft: bool) -> dict[str, dict]:
    """set -> label -> (shot, measurements, picture). Stops unless every picture is current."""
    build, table, bad, out = plan.current_build(), plan.sets(), {}, {}
    for name in dict.fromkeys(n for k in keys for n in SHEETS[k][0]):
        out[name] = {}
        for text, s in table[name]:
            st = plan.state(s, build)
            if st != "done":
                bad[plan.name(s)] = st
            data = plan.result(s) if st in ("done", "draft") else None
            out[name][text] = (s, data)
    texts = words()
    if texts["version"] != cand.VERSION or texts["build"] != build:
        bad["candidates.json"] = "outdated, run army_scan.py"
    if bad and not draft:
        raise SystemExit("No sheet written. Not usable with build " + json.dumps(build) + ":\n  " + "\n  ".join(f"{v:9}{k}" for k, v in bad.items())
                         + "\nRun: python army_plan.py render")
    return out


def make(key: str, sets: dict, draft: bool) -> Image.Image:
    shots = {n: {k: (s, data, picture(s, draft)) for k, (s, data) in sets[n].items()} for n in SHEETS[key][0]}
    cards = {"candidates": lambda: risk_cards(words()), "concept": lambda: [concept_table()],
             "shown100": lambda: [Block("人數規則", [(words()["rule"]["text"], INK), (words()["rule"]["spacing_text"], INK)]), rule_table(words())],
             "candidates_game": lambda: [Block("沒有影子時", [("現在的遊戲場景沒有士兵影子，空隙露出淺色車道，隊伍看起來比展示場景鬆，也比較淡。", INK)])]}
    return compose(key, cells_for(key, shots, draft), cards.get(key, list)(), draft)


def scan_sheet(draft: bool) -> Image.Image:
    """army_scan.py's result as one table, grouped by drawn count so pitches compare like for like."""
    scan = json.loads((plan.OUT / "scan.json").read_text())
    if scan["build"] != plan.current_build() and not draft:
        raise SystemExit("scan.json is outdated, run army_scan.py")
    chosen = {(c["pitch"], c["at_300"]): k for k, c in cand.CHOICES.items()}
    line = lambda r: (f"{r['pitch']}°", pct(r["visible_mean"]), pct(r["cape_visible"]), pct(r["legs_visible"]), f"{r['height_px_1080']:.0f} px", f"{r['cape_px'] * 2.25:.0f}")  # noqa: E731
    rows, marked = [("畫幾人", "", "俯角", "身體", "披肩", "褲子", "士兵高", "披肩面積")], {}
    for d in (300, 200, 150, 120, 100, 75):
        for i, p in enumerate((32, 40, 48, 55)):
            tag = chosen.get((p, d), "現在" if (p, d) == (32, 300) else "")
            if tag:
                marked[len(rows)] = "#E9ECF2" if tag == "現在" else "#FBEBD3"
            rows.append((f"{d} 人" if not i else "", tag, *line(cand.row(scan, 300, p, d))))
    notes = ["畫 100 到 200 人時，俯角越大，身體和褲子露出越多，但士兵越矮、披肩越小。", "同樣的俯角，畫得越少，每個人看得越清楚。", "士兵高和披肩面積（每人平均像素）以 1080 寬手機計算。"]
    exact = plan.OUT / "exact.json"
    if exact.exists() and (draft or json.loads(exact.read_text())["build"] == scan["build"]):
        for r in json.loads(exact.read_text())["rows"]:
            d = r["difference"]
            parts = "、".join(f"{word} {d[k] * 100:+.1f}" for word, k in (("身體", "body"), ("披肩", "cape"), ("背包", "pack"), ("褲子", "trousers")))
            notes.append(f"核對：300 人畫 {r['drawn']} 人、俯角 {r['pitch']}° 時，另外逐一算圖比對。表裡的數字差了（百分點）：{parts}。")
    elif not draft:
        raise SystemExit("exact.json is missing or outdated, run army_scan.py --exact")
    return compose("scan", [], [Table(rows, (14, 190, 330, 510, 690, 870, 1040, 1230), marked), Block("怎麼看", [(n, INK) for n in notes])], draft)


def archive(folder: Path, writing: set[str]) -> None:
    """Moves out every sheet that is about to be replaced or that another build made."""
    index = folder / "index.json"
    known = json.loads(index.read_text()) if index.exists() else {}
    old = [f for f in folder.glob("*.jpg") if f.name in writing or known.get(f.name) != stamp()]
    if old:
        to = folder.parent / "sheets_old" / time.strftime("%m%d_%H%M%S")
        to.mkdir(parents=True)
        for f in old:
            shutil.move(f, to / f.name)
            known.pop(f.name, None)
        print(f"moved {len(old)} old sheets to {to}")
    index.write_text(json.dumps({**known, **dict.fromkeys(sorted(writing), stamp())}, indent=1))


def deliver(folder: Path, draft: bool) -> None:
    sets = load([*DELIVER, "phone"], draft)
    folder.mkdir(parents=True, exist_ok=True)
    names = [f"{n}.jpg" for n in (*DELIVER.values(), *DELIVER_PHONE.values())]
    for f in folder.glob("*.jpg"):
        if f.name[:2] in {n[:2] for n in names}:
            f.unlink()  # an earlier delivery of the same numbers
    for key, file in DELIVER.items():
        save(make(key, sets, draft), folder / f"{file}.jpg")
    for text, file in DELIVER_PHONE.items():
        save(phone_picture(sets["phone"][text][0], draft), folder / f"{file}.jpg")


def save(im: Image.Image, path: Path) -> None:
    im.save(path, quality=90)
    print(path, im.size)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sets", default="", help=f"comma separated: scan, {', '.join(SHEETS)}")
    ap.add_argument("--deliver", type=Path, help="write only the user's numbered sheets, into this folder")
    ap.add_argument("--out", type=Path, default=plan.OUT / "sheets")
    ap.add_argument("--draft", action="store_true", help="allow missing and unfinished pictures; needs --out or --deliver")
    a = ap.parse_args()
    if a.draft and not a.deliver and a.out == plan.OUT / "sheets":
        ap.error("--draft must not write into the real sheets folder")
    if a.deliver:
        return deliver(a.deliver, a.draft)
    keys = a.sets.split(",") if a.sets else ["scan", *SHEETS]
    sets = load([k for k in keys if k != "scan"], a.draft)
    first = {"scan": scan_sheet(a.draft)} if "scan" in keys else {}
    a.out.mkdir(parents=True, exist_ok=True)
    archive(a.out, {f"{k}.jpg" for k in keys})
    for key in keys:
        save(first.get(key) or make(key, sets, a.draft), a.out / f"{key}.jpg")


if __name__ == "__main__":
    main()
