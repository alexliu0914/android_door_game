"""Running Godot for films.py, and putting its frames together as films, sheets and the cost table."""

import json
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[4]
DRIVER = Path(__file__).with_name("films_driver.gd")
FPS = 30
NOTE = "Godot 實際算圖（電腦軟體算圖，非手機畫面）"
FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"


def shot(name, size, seconds=5.0, events=(), warm=60, still=False, **options):
    """One capture: options become r5_capture_args.gd's arguments, True a bare flag."""
    args = []
    for key, value in options.items():
        args.append("--" + key.replace("_", "-"))
        if value is not True:
            args.append(str(value))
    frames = 1 if still else round(seconds * FPS)
    args += ["--frames", str(frames), "--warm", str(warm)]
    ordered = [[float(e[0]), e[1], e[2]] for e in sorted(events, key=lambda e: e[0])]
    return {"name": name, "size": list(size), "args": args, "events": ordered, "frames": frames}


# --- running Godot --------------------------------------------------------------------------------


def godot():
    version = (ROOT / ".godot-version").read_text().strip()
    kept = Path.home() / ".cache/battle-evolution/godot"
    found = [os.environ.get("GODOT", ""), *map(str, kept.glob(version + "*/godot"))]
    for path in found:
        if path and Path(path).exists():
            return path
    sys.exit("No Godot %s: run tools/install_godot.sh or set GODOT" % version)


def others_wait(lock):
    """Somebody wants the lock alone (an import): let them in before starting the next capture."""
    inode = ":%d " % os.stat(lock).st_ino
    return any("->" in row and inode in row for row in Path("/proc/locks").read_text().splitlines())


def capture(job, out, engine, threads):
    folder = out / "shots" / job["name"]
    wanted = json.dumps(job, sort_keys=True)
    done = folder / "done.json"
    if done.exists() and done.read_text() == wanted:
        return
    brief = folder / "job.json"
    task = json.dumps(dict(job, args=["--out", str(folder)] + job["args"]))
    if done.exists() or not brief.exists() or brief.read_text() != task:
        shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True, exist_ok=True)
    brief.write_text(task)
    size = "%dx%d" % tuple(job["size"])
    command = ["xvfb-run", "-a", "-s", "-screen 0 %sx24" % size, engine, "--path", str(ROOT)]
    command += ["--rendering-driver", "opengl3", "--resolution", size, "--fixed-fps", str(FPS)]
    command += ["-s", str(DRIVER), "--", str(brief)]
    lock = os.environ.get("R5_LOCK", "")
    if lock:
        while others_wait(lock):
            time.sleep(1)
        command = ["flock", "-s", "-o", lock] + command
    env = dict(os.environ, LP_NUM_THREADS=str(threads))
    started = time.time()
    with open(folder / "log.txt", "w") as log:
        code = subprocess.run(command, stdout=log, stderr=log, env=env).returncode
    made = len(list(folder.glob("*.jpg")))
    text = (folder / "log.txt").read_text()
    wrong = [r for r in text.splitlines() if "SCRIPT ERROR" in r or "USER ERROR" in r]
    good = code == 0 and made == job["frames"] and not wrong
    word = "ok" if good else "FAILED (code %d, %d pictures) %s" % (code, made, wrong[:2])
    print("%-28s %4d frames %5.0f s  %s" % (job["name"], made, time.time() - started, word))
    sys.stdout.flush()
    if good:
        done.write_text(wanted)


# --- putting it together --------------------------------------------------------------------------


def font(size):
    return ImageFont.truetype(FONT, size)


def write(draw, at, text, size, color=(255, 255, 255)):
    edge = {"stroke_width": max(size // 9, 2), "stroke_fill": (0, 0, 0)}
    draw.text(at, text, font=font(size), fill=color, **edge)


def lines_of(cell, fact):
    if cell["labels"] is None:
        return []
    lines = cell["labels"](fact)
    return [lines] if isinstance(lines, str) else lines


class Board:
    """The still part of a film or sheet: where each panel goes."""

    def __init__(self, title, columns, cells, shots):
        self.title, self.cells, self.shots = title, cells, shots
        self.sizes = []
        for cell in cells:
            w, h = cell["shot"]["size"]
            share = cell["crop"][1] if cell["crop"] else 1.0
            self.sizes.append((cell["width"], round(cell["width"] * h * share / w)))
        rows = [range(i, min(i + columns, len(cells))) for i in range(0, len(cells), columns)]
        self.width = max(sum(self.sizes[i][0] for i in row) for row in rows)
        self.places, y = {}, 0
        for row in rows:
            x = 0
            tall = max(self.sizes[i][1] for i in row)
            for i in row:
                self.places[i] = (x, y + (tall - self.sizes[i][1]) // 2)
                x += self.sizes[i][0]
            y += tall
        self.type = max(22, min(30, self.width // 45))
        self.strip = self.type * 3 + 6
        self.width += self.width % 2
        self.height = y + self.strip
        self.height += self.height % 2
        self.top = y
        self.facts = [
            json.loads((shots / c["shot"]["name"] / "facts.json").read_text()) for c in cells
        ]

    def picture(self, k):
        out = Image.new("RGB", (self.width, self.height), (18, 22, 28))
        draw = ImageDraw.Draw(out)
        for i, cell in enumerate(self.cells):
            at = min(k, cell["shot"]["frames"] - 1)
            with Image.open(self.shots / cell["shot"]["name"] / ("%05d.jpg" % at)) as taken:
                image = taken.convert("RGB")
            if cell["crop"]:
                top = round(cell["crop"][0] * image.height)
                tall = round(cell["crop"][1] * image.height)
                image = image.crop((0, top, image.width, top + tall))
            x, y = self.places[i]
            out.paste(image.resize(self.sizes[i], Image.LANCZOS), (x, y))
            big = max(18, cell["width"] // 22)
            write(draw, (x + 12, y + 10), cell["title"], big, (255, 226, 120))
            for r, line in enumerate(lines_of(cell, dict(self.facts[i][at], t=at / FPS))):
                small = max(15, cell["width"] // 29)
                write(draw, (x + 12, y + 16 + big + r * (small + 7)), line, small)
        draw.text((12, self.top + 6), self.title, font=font(self.type), fill=(255, 255, 255))
        at = (12, self.top + 10 + self.type)
        draw.text(at, NOTE, font=font(self.type - 2), fill=(255, 190, 90))
        return out


def make_film(name, film, out):
    board = Board(*film, out / "shots")
    frames = max(c["shot"]["frames"] for c in board.cells)
    target = out / (name + ".mp4")
    command = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24"]
    command += ["-s", "%dx%d" % (board.width, board.height), "-r", str(FPS), "-i", "-"]
    # Every film stays under 25 MB, the long ones by a lower peak rate.
    rate = min(8.0, 180.0 * FPS / frames)
    command += ["-c:v", "libx264", "-preset", "medium", "-crf", "20", "-maxrate", "%.1fM" % rate]
    command += ["-bufsize", "%.1fM" % (rate * 2.0), "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(target)]
    pipe = subprocess.Popen(command, stdin=subprocess.PIPE)
    with ThreadPoolExecutor(3) as pool:
        for start in range(0, frames, 30):
            batch = range(start, min(start + 30, frames))
            for image in pool.map(board.picture, batch):
                pipe.stdin.write(image.tobytes())
    pipe.stdin.close()
    if pipe.wait() != 0:
        sys.exit("ffmpeg failed for " + name)
    size = target.stat().st_size / 1e6
    print("%s: %d frames, %.1f s, %.1f MB" % (target, frames, frames / FPS, size))


def make_sheet(name, sheet, out):
    target = out / (name + ".jpg")
    picture = Board(*sheet, out / "shots").picture(0)
    picture.save(target, quality=90)
    print("%s: %dx%d, %.1f MB" % (target, *picture.size, target.stat().st_size / 1e6))


def make_cost(out, engine):
    """Run alone: the milliseconds are only comparable with each other, and only in one run."""
    job = shot("cost", (540, 1158), still=True, model="standard", mode="baseline", count=1)
    folder = out / "shots" / "cost"
    shutil.rmtree(folder, ignore_errors=True)
    capture(dict(job, cost=True, frames=0), out, engine, 1)
    rows = json.loads((folder / "cost.json").read_text())
    for r in rows:
        r["times_r2"] = r["software_draw_ms"] / rows[0]["software_draw_ms"]
    warning = (
        "這不是手機的數字，只能看相對倍數。電腦 CPU 軟體算圖（Mesa llvmpipe，1 執行緒，540x1158），"
        "毫秒只能在本表內互相比較；手機的 FPS 與發熱必須在手機上量。"
    )
    whole = {"warning": warning, "rows": rows}
    (out / "cost.json").write_text(json.dumps(whole, ensure_ascii=False, indent=1))
    text = ["# 相對成本表", "", "**%s**" % warning, ""]
    text += ["Draw call 與三角面是引擎的計數。士兵頂點＝模型頂點 × 畫出人數，引擎不計場景頂點。"]
    text += ["程式 ms 是每步的中位數（模擬、隊形、寫入批次），算圖 ms 是整張畫面的中位數。"]
    text += ["主要看「反鋸齒關」：那是 App 的開啟狀態，也同遊戲。倍數以第一列（R2 Standard 300）為 1。"]
    text += ["同一情況重測，算圖 ms 可差三成以上，所以只看倍數，不看小差距。", ""]
    head = ["情況", "真實／畫出", "draw calls", "場景三角面", "其中士兵", "士兵頂點"]
    head += ["程式 ms（P95）", "**算圖 ms，反鋸齒關**", "倍數", "算圖 ms，MSAA 2x（參考）"]
    for kind, title in ((0, "八個效能情況"), (1, "動畫開關、只有環境")):
        text += ["## " + title, "", "| " + " | ".join(head) + " |", "|" + " --- |" * len(head)]
        for r in rows:
            if r["test"] != kind:
                continue
            cells = [r["name"], "%d／%d" % (r["real"], r["figures"]), "%d" % r["draw_calls"]]
            counts = ("triangles", "soldier_triangles", "soldier_vertices")
            cells += ["{:,.0f}".format(r[k]) for k in counts]
            cells += ["%.2f（%.2f）" % (r["script_ms"], r["script_ms_p95"])]
            cells += ["**%.0f**" % r["software_draw_ms"], "×%.1f" % r["times_r2"]]
            cells += ["%.0f" % r["software_draw_ms_msaa_2x"]]
            text.append("| " + " | ".join(cells) + " |")
        text.append("")
    (out / "cost.md").write_text("\n".join(text))
    print("\n".join(text))
