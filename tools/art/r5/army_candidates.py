"""The three candidate combinations, and candidates.json: their reasons, costs and risks in words.

The choices are fixed here; every number in the words comes from army_scan.py's result, so the text
cannot drift from the measurements. write() stops when a claim is no longer true for the soldiers
measured: then the choice, or the sentence, has to be thought over again.

  python army_candidates.py            # rewrite candidates.json from the existing scan.json
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import army_math as am

OUT = Path(__file__).resolve().parent / "out" / "army"
FILE = OUT / "candidates.json"

# at_300: figures drawn for 300 soldiers (army_math.drawn_count gives the rest);
# at_30: spacing factor of squads up to 30 men, back to 1 at 100 (army_math.small_spread).
# C1 against C2 changes only the pitch, C3 against C1 only the number drawn.
CHOICES = {
    "C1": {"title": "俯角 40°", "pitch": 40, "scale": 1.0, "at_300": 150, "at_30": 1.30},
    "C2": {"title": "鏡頭不變", "pitch": 32, "scale": 1.0, "at_300": 150, "at_30": 1.30},
    "C3": {"title": "人最多", "pitch": 40, "scale": 1.0, "at_300": 200, "at_30": 1.30},
}
BEST = "C2"
RULE_SIZES = (10, 20, 30, 45, 60, 80, 100, 150, 200, 250, 300)
VERSION = hashlib.sha1(json.dumps([CHOICES, BEST], sort_keys=True).encode()).hexdigest()[:4]


def settings(name: str, real: int) -> dict:
    """The shot settings of a candidate for this many real soldiers."""
    c = CHOICES[name]
    n = am.drawn_count(real, c["at_300"])
    return {"count": real, "pitch": c["pitch"], "scale": c["scale"], "spacing_factor": round(am.small_spread(real, c["at_30"]), 4), "shown": n if n < real else None}


def row(scan: dict, count: int, pitch: int, drawn: int, scale: float = 1.0, spacing: float = 1.0) -> dict:
    for r in scan["rows"]:
        if (r["count"], r["pitch"], r["drawn"]) == (count, pitch, drawn) and abs(r["scale"] - scale) < 1e-6 and abs(r["spacing"] - spacing) < 1e-3:
            return r
    raise KeyError(f"army_scan.py did not measure {(count, pitch, drawn, scale, spacing)}")


def candidate_row(scan: dict, name: str, real: int) -> dict:
    s = settings(name, real)
    return row(scan, real, s["pitch"], s["shown"] or real, s["scale"], s["spacing_factor"])


def pct(v: float) -> str:
    return f"{v * 100:.0f}%"


def _claims(scan: dict) -> dict[str, bool]:
    """What the words below say, as conditions."""
    r = lambda *a, **k: row(scan, *a, **k)  # noqa: E731
    out = {}
    for d in (120, 150, 200):
        a, b = r(300, 32, d), r(300, 40, d)
        out[f"drawn {d}: 40 degrees shows more body and legs"] = b["visible_mean"] > a["visible_mean"] and b["legs_visible"] > a["legs_visible"]
        out[f"drawn {d}: 32 degrees gives taller soldiers and bigger capes"] = a["height_px_1080"] > b["height_px_1080"] and a["cape_px"] > 1.1 * b["cape_px"]
    for p in (32, 40):
        out[f"pitch {p}: fewer drawn, more seen of each"] = r(300, p, 100)["visible_mean"] > r(300, p, 120)["visible_mean"] > r(300, p, 150)["visible_mean"] > r(300, p, 200)["visible_mean"] > r(300, p, 300)["visible_mean"]
    out["capes at 32 degrees: hidden with 300 drawn, clear with 150"] = r(300, 32, 300)["cape_visible"] < 0.6 and r(300, 32, 150)["cape_visible"] > 0.95
    small, base = r(300, 32, 150, scale=0.90), r(300, 32, 150)
    out["x0.90 shows more legs but smaller capes"] = small["legs_visible"] > base["legs_visible"] and small["cape_px"] < 0.92 * base["cape_px"]
    a, b = r(30, 32, 30), r(30, 32, 30, spacing=1.30)
    out["30 men: x1.30 makes capes clear"] = b["cape_visible"] > 0.9 and b["cape_visible"] - a["cape_visible"] > 0.15
    for d in (100, 120, 150, 200):
        q = [r(300, p, d) for p in (32, 40, 48, 55)]
        out[f"drawn {d}: every steeper pitch shows more, smaller"] = all(b["visible_mean"] >= a["visible_mean"] - 0.005 and b["legs_visible"] >= a["legs_visible"] - 0.005 and b["cape_px"] < a["cape_px"] for a, b in zip(q, q[1:]))
    front = {d: abs(r(300, 32, d)["front_row_drawn"][1] - r(300, 32, d)["front_row_real"][1]) for d in (200, 150, 120, 100, 75)}
    out["150 drawn keeps the front row's width best"] = min(front, key=front.get) == 150
    out["the best one fits the lane in the middle"] = all(candidate_row(scan, BEST, n)["pushed_in_drawn"] == 0 for n in RULE_SIZES)
    c = scan["churn"][str(CHOICES[BEST]["at_300"])]
    out["one death takes one figure at most, nobody jumps"] = c["figures_removed_per_death_max"] <= 1 and c["steps_with_mean_move_over_0.1_m"] == 0
    return out


def write(scan: dict) -> dict:
    wrong = [k for k, ok in _claims(scan).items() if not ok]
    if wrong:
        raise SystemExit("candidates.json NOT written; the new soldiers no longer bear out:\n  " + "\n  ".join(wrong))
    r = lambda *a, **k: row(scan, *a, **k)  # noqa: E731
    best = CHOICES[BEST]
    k300, p = best["at_300"], best["pitch"]
    now, b32, b40, dense = r(300, 32, 300), r(300, 32, 150), r(300, 40, 150), r(300, 40, 200)
    now30, wide30, mid30 = r(30, 32, 30), r(30, 32, 30, spacing=1.30), r(30, 32, 30, spacing=1.15)
    now100, best100 = r(100, 32, 100), candidate_row(scan, BEST, 100)
    over = scan["overflow_300_real"]
    w15, w30, wall = over["150_1.15"], over["150_1.3"], over[f"{k300}_1"]["wall"]
    churn = scan["churn"][str(k300)]
    far = b32["real_to_nearest_drawn"]
    k100 = am.drawn_count(100, k300)
    own30 = wide30["drawn_to_own_real"]
    side30 = float(abs(am.slots(30)[:, 0]).max()) * (best["at_30"] - 1)
    area = lambda a, b: pct(abs(1 - a["army_share_of_screen"] / b["army_share_of_screen"]))  # noqa: E731
    per_soldier = 300 / k300
    out = {
        "version": VERSION, "build": scan["build"], "best": BEST,
        "rule": {
            "text": f"30 人以內全部畫出；300 人畫 {k300} 人；中間按比例，例如 100 人畫 {k100} 人。",
            "spacing_text": f"30 人以內站開到 ×{best['at_30']:.2f}，人越多越靠攏，100 人起回到 ×1.00。",
            "drawn": {str(n): am.drawn_count(n, k300) for n in RULE_SIZES},
            "tested": {str(n): {k: candidate_row(scan, BEST, n)[k] for k in ("drawn", "spacing", "visible_mean", "cape_visible", "legs_visible")} for n in RULE_SIZES}},
        **{k: {**{x: c[x] for x in ("title", "pitch", "scale")}, "small_squad_spacing": c["at_30"], "shown": {str(n): am.drawn_count(n, c["at_300"]) for n in (30, 100, 300)},
               "scan": {str(n): candidate_row(scan, k, n) for n in (30, 100, 300)}} for k, c in CHOICES.items()},
        "today": {"pitch": 32, "scale": 1.0, "drawn": 300, "scan": now},
        "pitch_at_the_same_drawn_count": {str(d): {str(q): {k: r(300, q, d)[k] for k in ("visible_mean", "cape_visible", "cape_px", "legs_visible", "height_px_1080")} for q in (32, 40, 48, 55)} for d in (100, 120, 150, 200)},
        "pitch_why": f"鏡頭：畫同樣 150 人時，40° 看得到的身體（{pct(b40['visible_mean'])}）和褲子（{pct(b40['legs_visible'])}）比 32°（{pct(b32['visible_mean'])}、{pct(b32['legs_visible'])}）多；"
                    f"32° 的士兵較高（{b32['height_px_1080']:.0f} 對 {b40['height_px_1080']:.0f} px），披肩面積大 {b32['cape_px'] / b40['cape_px'] * 100 - 100:.0f}%，而且不必改遊戲鏡頭。兩者很接近，選 32° 是為了士兵大、改動小。",
        "count_why": f"人數：在同一個 32° 鏡頭，從畫 300 人降到 150 人，披肩從 {pct(now['cape_visible'])} 變成 {pct(b32['cape_visible'])}，這才是主要的改善，和鏡頭無關。",
        "drawn_why": f"畫 150 人：剛好是每 2 個真人畫 1 個，前排寬度也最接近真實隊伍（{b32['front_row_drawn'][1]:.1f} 對 {b32['front_row_real'][1]:.1f} m）。額外測試的 120 人褲子看得更多（{pct(r(300, 32, 120)['legs_visible'])}），但前排變寬到 {r(300, 32, 120)['front_row_drawn'][1]:.1f} m，人也更少。",
        "scale_why": f"大小：縮小也能多看到腿：×0.90 時褲子 {pct(r(300, 32, 150, scale=0.90)['legs_visible'])}，但披肩面積只剩 {pct(r(300, 32, 150, scale=0.90)['cape_px'] / b32['cape_px'])}。所以維持 ×1.00。",
        "spacing_why": f"間距：300 人時不放寬。×1.15 讓士兵離自己的碰撞點最遠 {r(300, 32, 300, spacing=1.15)['drawn_to_own_real']['max']:.1f} m，×1.30 最遠 {r(300, 32, 300, spacing=1.30)['drawn_to_own_real']['max']:.1f} m；"
                       f"×1.30 在車道中央就會超出 {w30['centre']['overflow_drawn_m']:.2f} m（畫 150 人時 {w30['centre']['pushed_in_drawn']} 人），靠牆時 {w30['wall']['pushed_in_drawn']} 人擠在牆邊（×1.15 時 {w15['wall']['pushed_in_drawn']} 人）。",
        "small_army_why": f"小隊：30 人以內不能再少畫，所以改站開：×1.00 時披肩只看得到 {pct(now30['cape_visible'])}，×1.15 有 {pct(mid30['cape_visible'])}，×1.30 有 {pct(wide30['cape_visible'])}。"
                          f"車道很寬，放得下。代價是士兵離自己的碰撞點平均 {own30['mean']:.2f} m，最後排最遠 {own30['max']:.2f} m，左右邊緣各多出 {side30:.2f} m。",
        "costs": [f"300 人只看到 {k300} 人，軍隊占畫面的面積比現在少 {area(b32, now)}。", f"真實人數從 30 變 300 是 10 倍，畫面上只有 {k300 / 30:.0f} 倍。",
                  f"褲子只看得到 {pct(b32['legs_visible'])}（40° 是 {pct(b40['legs_visible'])}）。",
                  f"100 人畫 {k100} 人，褲子 {pct(best100['legs_visible'])}，現在是 {pct(now100['legs_visible'])}。"],
        "風險": [
            {"title": "子彈", "text": f"遊戲從每個真人的位置開槍。300 人裡有 {far['over_0.2_m']} 人離最近的畫面士兵超過 20 公分，最遠 {far['max'] * 100:.0f} 公分，子彈會像從空地飛出。",
             "answer": f"每個畫面士兵固定代表 1 到 {per_soldier:.0f} 個真人，他們的子彈改從他的槍口畫出，命中判定不變。"},
            {"title": "陣亡和補兵", "text": f"300 人減到 200 人死了 100 人，畫面只少 {churn['figures_removed_total']} 人；補兵也是每 2 個左右才多 1 個。補兵動畫現在一人一份，將來的受擊和倒地動畫也會是；沒畫出來的人會失去效果，倒下的位置也可能和被打到的位置不同。",
             "answer": "效果交給代表他的那個士兵播放；實際人數以介面上的數字為準。"},
            {"title": "陷阱和 Boss 攻擊", "text": f"判定仍看真人的位置。隊伍外形最多差 {b32['outline_error_max_m'] * 100:.0f} 公分，前緣最多差 {b32['front_edge_error_max_m'] * 100:.0f} 公分；30 人站開後左右各多出 {side30 * 100:.0f} 公分。會看到「碰到了卻沒事」或相反。",
             "answer": "地上的攻擊範圍照真人位置畫；手機上試玩確認感受。"},
            {"title": "靠牆", "text": f"隊伍推到牆邊時，遊戲會把外側的人擠在牆邊。真人有 {wall['pushed_in_real']} 人被擠住，畫面上是 {wall['pushed_in_drawn']} 人，其中 {wall['inside_another_drawn']} 人和別人重疊。現在的遊戲也會重疊。",
             "answer": "先照遊戲規則畫；若難看，再讓畫面上的士兵改成往內側擠。"},
            {"title": "人數感", "text": "畫面人數和真實人數不同，玩家會覺得軍隊變小。", "answer": "介面必須一直顯示真實人數。這些圖裡沒有介面。"}],
        "需要手機測試": ["子彈改從槍口畫出後，是否還像每個人都在開火", "連續陣亡時，人數減少看起來是否合理", "被尖刺或 Boss 打到時，損失和畫面是否對得上", "推到牆邊時，重疊是否刺眼", "褲子只露一半，實機上是否介意；介意就改 40°"],
        "stability": {**churn, "text": f"一次死一個人，畫面上最多少一個士兵，其他人不換位置，只慢慢靠攏（每次最多 {churn['largest_move_of_a_remaining_figure_mm'] / 10:.1f} 公分）。試算 300 人減到 200 人：{churn['deaths']} 次裡有 {churn['steps_with_mean_move_over_0.1_m']} 次整隊重排。"},
        "overflow_300_real": over,
    }
    for name, words in (("C1", f"和 C2 只差鏡頭。身體和褲子露出較多；士兵較矮，披肩較小，前方車道在畫面上占得較多。要改遊戲鏡頭。"),
                        ("C2", f"只改「畫幾個人」。同樣畫 150 人時，士兵和披肩最大；褲子比 40° 被擋得多。"),
                        ("C3", f"和 C1 只差人數，多畫 50 人。隊伍最滿，披肩仍看得到；身體和褲子被擋得最多。")):
        out[name]["why_short"] = words
    out["C3"]["why"] = f"畫 200 人：身體 {pct(dense['visible_mean'])}、披肩 {pct(dense['cape_visible'])}、褲子 {pct(dense['legs_visible'])}。"
    FILE.write_text(json.dumps(out, indent=1, ensure_ascii=False))
    print("wrote", FILE)
    return out


if __name__ == "__main__":
    write(json.loads((OUT / "scan.json").read_text()))
