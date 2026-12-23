"""The two army panels of infantry-concept.jpg, measured and rebuilt.

  python army_concept.py            # camera fit, measurements; writes out/army/concept.json

Every soldier of the panels was read off the picture (helmet top and middle, panel pixels). One
pinhole camera is fitted to their sizes, the road's width and the horizon. The painting is not one
strict perspective (its road closes in more slowly than its soldiers shrink), so the fit is a
compromise; the leftovers are in the JSON. Soldiers then stand where that camera sees them.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np

import army_candidates as cand
import army_math as am

OUT = Path(__file__).resolve().parent / "out" / "army"
PANEL = (343, 710)  # both panels; the second is cut off at 321 by the picture's edge
AXIS = 186.0  # the road's middle line, 14.5 px right of the panel's middle
# (helmet middle x, helmet top y, lowest foot y)
FEW = [(146, 306, 354), (189, 309, 355), (109, 326, 376), (225, 332, 381), (256, 323, 372), (163, 347, 400), (73, 353, 406), (124, 367, 422), (194, 378, 439),
       (237, 380, 435), (286, 357, 413), (47, 388, 448), (95, 400, 463), (152, 409, 472), (272, 397, 455), (310, 420, 491), (46, 450, 524), (122, 455, 527),
       (190, 446, 520), (242, 435, 500), (75, 498, 585), (169, 505, 586), (280, 491, 567), (123, 551, 654), (233, 532, 635)]
# Helmet middle x and top y of the crowded panel, in pixels of a x3 crop that starts at y = 230.
MANY_X3 = [(511, 25), (563, 25), (613, 32), (467, 34), (421, 45), (662, 45), (338, 58), (381, 55), (479, 58), (527, 65), (574, 62), (619, 68), (714, 57), (441, 82),
           (772, 79), (291, 90), (682, 82), (341, 102), (474, 108), (417, 122), (528, 118), (591, 118), (642, 106), (737, 108), (287, 138), (347, 150), (481, 138),
           (699, 130), (826, 126), (393, 170), (453, 170), (563, 162), (622, 167), (673, 167), (779, 153), (236, 177), (740, 190), (520, 185), (857, 178), (413, 213),
           (807, 213), (715, 235), (896, 230), (369, 240), (469, 240), (553, 240), (659, 260), (428, 284), (630, 283), (715, 292), (937, 310), (183, 350), (253, 334),
           (840, 333), (524, 532), (955, 364), (957, 627), (957, 897),
           (310, 195), (606, 222), (255, 243), (185, 270), (859, 270), (785, 282), (312, 290), (520, 294), (453, 331), (347, 344), (586, 347), (663, 356), (763, 364),
           (405, 376), (505, 386), (878, 389), (143, 401), (297, 411), (206, 429), (711, 428), (585, 438), (819, 436), (453, 453), (80, 480), (349, 478), (912, 484),
           (663, 493), (234, 508), (756, 522), (151, 544), (413, 572), (50, 578), (620, 586), (851, 591), (268, 604), (717, 646), (474, 662), (350, 680), (136, 678),
           (578, 711), (859, 724), (208, 780), (420, 790), (720, 790), (57, 812), (548, 874), (300, 892), (828, 954), (122, 949), (388, 1056), (670, 1042), (213, 1162)]
ROAD_HALF = [(80, 71), (140, 92), (190, 109), (250, 129), (300, 146), (350, 165)]  # y, half width between the kerbs
HORIZON = 65
GATE_ROW = 202  # the row our gate stands on: the picture's own (190) is too far up for the fitted camera
BODY_WIDTH = 0.468  # our soldier across the arms, metres at scale 1 (army cache)
# The panel shows 25 soldiers; these spots fill its gaps up to 30.
FILL_30 = [(211, 0, 405), (28, 0, 485), (300, 0, 610), (30, 0, 615), (185, 0, 690)]


class FreeCamera(am.Camera):
    """A camera given directly: pitch, vertical field of view, height, and z of the lens."""

    def __init__(self, size, pitch: float, fov_y: float, height: float, z: float, shift_px: float = 0.0) -> None:
        self.size, self.pitch = size, pitch
        self.tan_y = math.tan(math.radians(fov_y / 2))
        self.tan_x = self.tan_y * size[0] / size[1]
        p = math.radians(pitch)
        self.right = np.array([1.0, 0.0, 0.0])
        self.up = np.array([0.0, math.cos(p), -math.sin(p)])
        self.back = np.array([0.0, math.sin(p), math.cos(p)])
        self.rest, self.pull = np.array([0.0, height, z]), 0.0
        self.shift = shift_px / size[0]  # lens shift, share of the width; + moves the picture right

    def project(self, pts) -> np.ndarray:
        out = super().project(pts)
        out[:, 0] += self.shift * self.size[0]
        return out

    def ground(self, px: np.ndarray, py: np.ndarray) -> np.ndarray:
        """Pixels to (x, z) on the ground."""
        u = ((np.asarray(px, float) / self.size[0] - self.shift) * 2 - 1) * self.tan_x
        v = (1 - 2 * np.asarray(py, float) / self.size[1]) * self.tan_y
        ray = -self.back + u[:, None] * self.right + v[:, None] * self.up
        t = -self.origin[1] / ray[:, 1]
        hit = self.origin + ray * t[:, None]
        return hit[:, [0, 2]]


def fit(pitch: float = 16.0, weight: float = 0.15) -> dict:
    """Least squares of field of view, camera height and model scale on the lane of 9 m.
    This pitch and weight put the horizon where the picture has it and the soldiers at its sizes;
    the far road then comes out narrower than painted."""
    from scipy.optimize import least_squares

    few = np.array(FEW, float)

    def parts(q):
        cam = FreeCamera(PANEL, pitch, q[0], q[1], 0.0)
        at = cam.ground(np.full(len(few), PANEL[0] / 2), few[:, 2])
        top = cam.project(np.stack([at[:, 0], np.full(len(at), 0.86 * q[2]), at[:, 1]], axis=1))[:, 1]
        sizes = (few[:, 2] - top) - (few[:, 2] - few[:, 1])
        y = np.array([r[0] for r in ROAD_HALF], float)
        z = cam.ground(np.full(len(y), PANEL[0] / 2), y)[:, 1]
        road = cam.project(np.stack([np.full(len(y), am.LANE_HALF), 0 * y, z], axis=1))[:, 0] - PANEL[0] / 2 - np.array([r[1] for r in ROAD_HALF])
        horizon = (0.5 - math.tan(math.radians(pitch)) / cam.tan_y / 2) * PANEL[1]
        return sizes, road, horizon

    def cost(q):
        sizes, road, horizon = parts(q)
        return np.concatenate([sizes, weight * road, [weight * (horizon - HORIZON)]])

    s = least_squares(cost, (50.0, 10.0, 1.3), x_scale=(10, 5, 0.3), bounds=((2 * pitch + 1, 1, 0.3), (120, 100, 5)))
    sizes, road, horizon = parts(s.x)
    return {"pitch": pitch, "fov_vertical": round(float(s.x[0]), 2), "height": round(float(s.x[1]), 3), "scale": round(float(s.x[2]), 3),
            "leftover": {"soldier_height_px_rms": round(float(np.sqrt((sizes**2).mean())), 1), "road_half_width_px": road.round(0).tolist(), "horizon_px": round(horizon - HORIZON, 0)}}


def camera(size: tuple[int, int], f: dict) -> FreeCamera:
    """The fitted camera, moved along the lane until our gate (z = -17) stands on GATE_ROW."""
    probe = FreeCamera(PANEL, f["pitch"], f["fov_vertical"], f["height"], 0.0)
    z = -17.0 - probe.ground(np.array([PANEL[0] / 2]), np.array([GATE_ROW]))[0, 1]
    return FreeCamera(size, f["pitch"], f["fov_vertical"], f["height"], z, (AXIS / PANEL[0] - 0.5) * size[0])


def _feet(f: dict, tops: np.ndarray) -> np.ndarray:
    """Foot rows for helmet rows: the size a soldier has at each row, from the readable 25."""
    few = np.array(FEW, float)
    a, b = np.polyfit(few[:, 1], few[:, 2] - few[:, 1], 1)
    return tops + a * tops + b


def layout(count: int, f: dict) -> tuple[np.ndarray, int]:
    """(positions x z, how many of them were read off the picture)."""
    cam = camera(PANEL, f)
    if count <= 30:
        pix = np.array(FEW + FILL_30, float)[:count]
        return _sorted(cam.ground(pix[:, 0], pix[:, 2])), min(count, len(FEW))
    many = np.array(MANY_X3, float) / 3 + (0, 230)
    pts = cam.ground(many[:, 0], _feet(f, many[:, 1]))
    read = len(pts)
    # The rest: the strip beyond the cut-off right edge, one more row at the head, then gaps, each
    # at the spot that keeps the largest distance to everybody else.
    rng = np.random.default_rng(4)

    def pool(n, y0, y1, half):
        y = rng.uniform(y0, y1, n)
        p = cam.ground(AXIS + rng.uniform(-1, 1, n) * half(y), y)
        return p[np.abs(p[:, 0]) < am.LANE_HALF - 0.45]

    right = cam.ground(rng.uniform(318, 350, 6000), rng.uniform(330, 640, 6000))
    right = right[right[:, 0] < am.LANE_HALF - 0.45]
    head = pool(9000, 254, 275, lambda y: 62 + (y - 254) * 0.9)
    inside = pool(20000, 275, 560, lambda y: np.minimum(80 + (y - 275) * 0.55, 150))
    for spots, n in ((right, 9), (head, 13), (inside, count)):
        for _ in range(max(min(n, count - len(pts)), 0)):
            d = np.sqrt(((spots[:, None] - pts[None]) ** 2 * (1.0, 0.45)).sum(-1)).min(1)
            pts = np.vstack([pts, spots[np.argmax(d)]])
    return _sorted(pts), read


def _sorted(p: np.ndarray) -> np.ndarray:
    return p[np.lexsort((np.round(p[:, 0], 6), np.round(p[:, 1], 6)))]


def _spacing(p: np.ndarray, body: float) -> dict:
    d = np.sqrt(((p[:, None] - p[None]) ** 2).sum(-1))
    np.fill_diagonal(d, np.inf)
    near = d.min(1)
    # Same-row neighbour: the nearest one that is mostly beside, not behind.
    dx, dz = np.abs(p[:, None, 0] - p[None, :, 0]), np.abs(p[:, None, 1] - p[None, :, 1])
    side = np.where((dz < 0.6 * dx) & (dx > 0), dx, np.inf).min(1)
    side = side[np.isfinite(side)]
    return {"nearest_neighbour_body_widths": round(float(np.median(near) / body), 2), "side_neighbour_body_widths": round(float(np.median(side) / body), 2),
            "nearest_neighbour_m_at_scale_1": round(float(np.median(near) / body * BODY_WIDTH), 2)}


def _in_game(count: int, pitch: float = am.GAME_PITCH, shown: int | None = None, scale: float = 1.0, spacing_factor: float = 1.0) -> dict:
    """The game's camera on this many soldiers, in the units the panels are measured in."""
    real, drawn, _, _ = am.layout(count, shown, spacing_factor)
    c = am.Camera((1080, 1920), pitch)
    c.pull = c.pull_to(real, spacing_factor)
    rear = float(drawn[:, 1].max())
    # Helmet top to lowest foot of our model, as the silhouettes of army_measure see it.
    px = [float(_tall(c, z, scale)) for z in (0.0, rear / 2, rear)]
    road = c.project([(-am.LANE_HALF, 0, rear), (am.LANE_HALF, 0, rear), (-am.LANE_HALF, 0, 0), (am.LANE_HALF, 0, 0)])[:, 0]
    return {"drawn": len(drawn), "height_px_at_1080_wide": [round(v) for v in px], "height_share_of_screen_front_middle_rear": [round(v / 1920, 4) for v in px],
            "lane_width_share_of_frame_at_front_row": round(float(road[3] - road[2]) / 1080, 2), "lane_width_share_of_frame_at_rear_row": round(float(road[1] - road[0]) / 1080, 2),
            "spacing": _spacing(drawn, BODY_WIDTH * scale), "camera_pull_m": round(float(c.pull), 2)}


def report() -> dict:
    """What the concept shows and what today's game shows, in the same units."""
    f = fit()
    few = np.array(FEW, float)
    size = few[:, 2] - few[:, 1]
    cam = camera(PANEL, f)
    pic = {}
    many = np.array(MANY_X3, float) / 3 + (0, 230)
    read = cam.ground(many[:, 0], _feet(f, many[:, 1]))
    h_many = _feet(f, many[:, 1]) - many[:, 1]
    for key, p, h in (("30", cam.ground(few[:, 0], few[:, 2]), size), ("150", read, h_many)):
        order = np.argsort(p[:, 1])
        h = h[order]
        k = max(len(h) // 10, 2)
        pic[key] = {"soldiers_counted_in_panel": len(p), "height_share_of_screen_front_middle_rear": [round(float(v) / PANEL[1], 4) for v in (h[:k].mean(), h[len(h) // 2 - k:len(h) // 2 + k].mean(), h[-k:].mean())],
                    "height_px_at_1080_wide": [round(float(v) * 1080 / PANEL[0]) for v in (h[:k].mean(), h[len(h) // 2 - k:len(h) // 2 + k].mean(), h[-k:].mean())],
                    "spacing": _spacing(p, BODY_WIDTH * f["scale"])}
    game, best = {}, {}
    for n in (30, 150, 300):
        game[str(n)] = _in_game(n)
        chosen = cand.settings(cand.BEST, n)
        best[str(n)] = _in_game(n, chosen["pitch"], chosen["shown"], chosen["scale"], chosen["spacing_factor"])
    slope, base = np.polyfit(*np.array(ROAD_HALF, float).T, 1)
    share = lambda y: round(float(2 * (slope * y + base) / PANEL[0]), 2)  # noqa: E731
    at_front = float(few[:2, 2].mean())
    lane_in_soldiers = {"front_row": round(2 * (slope * at_front + base) / size[:2].mean(), 1), "today": round(2 * am.LANE_HALF / am.SOLDIER_HEIGHT, 1)}
    out = {"label": "概念圖構圖（非遊戲相機）", "fitted_camera": {**f, "fov_horizontal_9_16": round(2 * math.degrees(math.atan(math.tan(math.radians(f["fov_vertical"] / 2)) * 9 / 16)), 1),
                                                                       "fov_horizontal_panel": round(2 * math.degrees(math.atan(cam.tan_x)), 1), "z": round(float(cam.origin[2]), 2),
                                                                       "note": "scale is the soldier's size on today's 9 m lane"},
           "concept": {"panels": pic, "lane_width_share_of_frame_at_front_row_30": share(at_front), "lane_width_share_of_frame_at_rear_row_30": share(650), "note": "over 1 = the road is wider than the frame there (extended from its visible edges)",
                       "front_row_y_share_30": round(at_front / PANEL[1], 2), "rear_row_y_share_30": round(654 / PANEL[1], 2)},
           "game_today": game, "game_best": best, "lane_width_in_soldier_heights": lane_in_soldiers}
    c30, g30, c150, g150 = pic["30"], game["30"], pic["150"], game["150"]
    out["gap"] = {"soldier_height_px_factor_30": round(c30["height_px_at_1080_wide"][1] / g30["height_px_at_1080_wide"][1], 1),
                  "soldier_height_px_factor_150": round(c150["height_px_at_1080_wide"][1] / g150["height_px_at_1080_wide"][1], 1),
                  "spacing_factor_30": round(c30["spacing"]["nearest_neighbour_body_widths"] / g30["spacing"]["nearest_neighbour_body_widths"], 1),
                  "spacing_factor_150": round(c150["spacing"]["nearest_neighbour_body_widths"] / g150["spacing"]["nearest_neighbour_body_widths"], 1)}
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "concept.json").write_text(json.dumps(out, indent=1, ensure_ascii=False))
    return out


def _tall(cam, z: float, scale: float) -> float:
    """Silhouette height in pixels: helmet dome, body and the kicked-back boot of a running soldier."""
    p = cam.project([(0, 0.70 * scale, z - 0.15 * scale), (0, 0.80 * scale, z - 0.12 * scale), (0, 0.86 * scale, z), (0, 0.80 * scale, z + 0.12 * scale), (0, 0.0, z), (0, 0.10 * scale, z + 0.28 * scale)])
    return p[:, 1].max() - p[:, 1].min()


if __name__ == "__main__":
    print(json.dumps(report(), indent=1, ensure_ascii=False))
    for n in (30, 150):
        pts, read = layout(n, fit())
        print(n, "drawn", len(pts), "read off the picture", read, "x", pts[:, 0].min().round(2), pts[:, 0].max().round(2), "z", pts[:, 1].min().round(2), pts[:, 1].max().round(2))
