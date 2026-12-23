"""Pure numbers of the army shots (no bpy): the game's formation and camera, copied from
src/sim/formation.gd and src/view/battle_camera.gd, and the representative layout.

Game space: x to the right of the screen, y up, z towards the camera, front row at z = 0.
Blender space: x_b = -x, y_b = z, z_b = y, so a soldier facing -Y runs away from the camera.
"""
from __future__ import annotations

import math
import random
from functools import lru_cache

import numpy as np

# battle.json, units.json, scenes/battle.tscn, battle_camera.gd
SPACING = 0.42
LANE_HALF = 4.5
UNIT_RADIUS = 0.2
FOV = 52.0  # horizontal, keep_aspect = KEEP_WIDTH
GAME_PITCH = 32.0
SQUAD_SCREEN_Y = 0.81
REST_HALF_WIDTH = 5.8
BOTTOM_LIMIT = 0.93
SIDE_LIMIT = 0.92
BODY_PAD = 0.4
SOLDIER_HEIGHT = 0.874
SQUEEZE_RATIO = 0.5


# --- formation -------------------------------------------------------------------------------
ROW = math.sqrt(3.0) * 0.5  # distance between hex rows, in spacings


@lru_cache(maxsize=None)
def _lattice(count: int) -> tuple:
    """Formation.hex_points for spacing 1 as (i, j) grid steps, nearest the centre first. A smaller
    count is always the start of a larger one, which is what keeps a shrinking army in place."""
    reach = math.ceil(math.sqrt(count)) + 2
    pts = [(i, j, i + 0.5 * (j % 2), j * ROW) for j in range(-reach, reach + 1) for i in range(-reach, reach + 1)]
    pts.sort(key=lambda p: (round((p[2] ** 2 + p[3] ** 2) / 1e-6), round(p[3], 9), round(p[2], 9)))
    return tuple(pts[:count])


def hex_points(spacing: float, count: int) -> np.ndarray:
    """Formation.hex_points: the `count` hex grid points nearest the origin, nearest first."""
    return np.array([p[2:] for p in _lattice(count)]) * spacing


def _front_first(pts: np.ndarray) -> np.ndarray:
    return np.lexsort((np.round(pts[:, 0], 6), np.round(pts[:, 1], 6)))


def slots(count: int, spacing: float = SPACING) -> np.ndarray:
    """Formation._slots for the round shape: (x, z), front row on z = 0, front to back."""
    pts = hex_points(spacing, count)
    pts[:, 1] -= pts[:, 1].min()
    return pts[_front_first(pts)]


@lru_cache(maxsize=None)
def phases(count: int = 400, variants: int = 4, seed: int = 11) -> tuple:
    """Run phase of each grid point, by its place in _lattice. It belongs to the point, so a death
    elsewhere never changes anybody's step. Neighbours differ where they can, all are equally common."""
    rnd, out, used = random.Random(seed), {}, [0] * variants
    for i, j, x, z in _lattice(count):
        near = [out.get(p) for p in ((i - 1, j), (i + 1, j))]
        odd = j % 2
        near2 = [out.get(p) for p in ((i - 1 + odd, j - 1), (i + odd, j - 1), (i - 1 + odd, j + 1), (i + odd, j + 1))]
        v = min(range(variants), key=lambda k: (near.count(k) * 10 + near2.count(k) * 2 + (used[k] - min(used)) * 0.5 + rnd.random()))
        out[i, j] = v
        used[v] += 1
    return tuple(out.values())


def drawn_count(real: int, at_300: int, full: int = 30) -> int:
    """The rule between 30 and 300: everybody up to `full` men, `at_300` of 300, proportional between."""
    return real if real <= full else round(full + (min(real, 300) - full) * (at_300 - full) / (300 - full))


def small_spread(real: int, at_30: float) -> float:
    """Extra air for small squads: `at_30` times the spacing up to 30 men, back to 1 at 100."""
    return 1.0 + (at_30 - 1.0) * min(max((100 - real) / 70, 0.0), 1.0)


def _centre_z(count: int) -> float:
    """From the front row to the middle of the real formation. The game's own value jumps by a whole
    row (0.36 m) whenever the foremost row empties; this is the straight line through it (over
    sqrt(count), 20 to 300 men, at most 0.20 m off), so the drawn army glides instead."""
    return 0.2158 * math.sqrt(count) - 0.0500


def _outline(pts: np.ndarray, centre: np.ndarray, bins: int = 48) -> np.ndarray:
    """Support function of the layout: how far it reaches in each direction from `centre`."""
    a = np.arange(bins) * math.tau / bins
    return ((pts - centre) @ np.stack([np.cos(a), np.sin(a)])).max(axis=0)


def front_edge(pts: np.ndarray, half: float) -> np.ndarray:
    """Foremost z in 17 columns, 0.8 m wide, across 90 % of the half width: the army's leading edge."""
    near = np.abs(pts[:, None, 0] - np.linspace(-0.9, 0.9, 17) * half) < 0.4
    return np.where(near, pts[:, None, 1], np.nan).min(axis=0, initial=np.inf, where=near)


def front_row(pts: np.ndarray) -> tuple[int, float]:
    """(soldiers in the foremost row, its width in metres)"""
    x = pts[np.isclose(pts[:, 1], pts[:, 1].min()), 0]
    return len(x), float(np.ptp(x))


def shape_error(real: np.ndarray, drawn: np.ndarray) -> dict:
    """How well the drawn army keeps the real one's outline, front edge and front row."""
    centre = np.array([0.0, real[:, 1].max() * 0.5])
    out = np.abs(_outline(drawn, centre) - _outline(real, centre))
    half = float(np.abs(real[:, 0]).max())
    edge = np.abs(front_edge(drawn, half) - front_edge(real, half))
    (n_real, w_real), (n_drawn, w_drawn) = front_row(real), front_row(drawn)
    return {"outline_error_mean_m": round(float(out.mean()), 3), "outline_error_max_m": round(float(out.max()), 3),
            "front_edge_error_mean_m": round(float(edge.mean()), 3), "front_edge_error_max_m": round(float(edge.max()), 3),
            "front_row_real": [n_real, round(w_real, 2)], "front_row_drawn": [n_drawn, round(w_drawn, 2)]}


def representative(count: int, shown: int) -> np.ndarray:
    """`shown` figures standing for `count` soldiers, in _lattice order: the game's own round
    formation for `shown` men, spread until it covers the same ground.

    One fixed centre and one fixed order: a death takes the outermost figure or nobody, and the rest
    only close up by the change of spacing, millimetres. A search over 24 other grid centres
    (`python army_math.py`) finds none that keeps outline, front edge and front row better."""
    pts = hex_points(SPACING * math.sqrt(count / shown), shown)
    pts[:, 1] += _centre_z(count)
    return pts


def lane_limit(half_width: float) -> float:
    """SquadSim.lane_limit: how far the squad centre can go to the side; half its extent may squeeze."""
    return max(LANE_HALF - (half_width + UNIT_RADIUS) * (1.0 - SQUEEZE_RATIO), 0.0)


def layout(count: int, shown: int | None = None, spacing_factor: float = 1.0, squad_x: float = 0.0) -> tuple[np.ndarray, np.ndarray, np.ndarray, dict]:
    """(real collision positions, drawn positions, run phase of each drawn one, info).

    squad_x is where the player holds the squad, limited to what the game allows; both the real and
    the drawn soldiers are then kept off the wall exactly as SquadSim.run does."""
    real_off = slots(count)
    if shown is None or shown >= count:
        raw = hex_points(SPACING, count)
        raw[:, 1] -= raw[:, 1].min()
    else:
        raw = representative(count, shown)
    order = _front_first(raw)
    drawn_off = raw[order] * spacing_factor
    phase = np.array(phases())[order]
    limit = lane_limit(float(np.abs(real_off[:, 0]).max()))
    x = min(max(squad_x, -limit), limit)
    edge = LANE_HALF - UNIT_RADIUS
    real, drawn = real_off + (x, 0.0), drawn_off + (x, 0.0)
    info = {"grid_spacing_m": round(SPACING * math.sqrt(count / len(raw)) * spacing_factor, 4), "squad_x": round(x, 3), "lane_limit": round(limit, 3)}
    for key, p in (("real", real), ("drawn", drawn)):
        over = np.abs(p[:, 0]) - edge
        p[:, 0] = np.clip(p[:, 0], -edge, edge)
        # What the clamp had to hold back, and who now stands in somebody else.
        info[f"overflow_{key}_m"], info[f"pushed_in_{key}"] = round(max(float(over.max()), 0.0), 3), int((over > 1e-6).sum())
        info[f"inside_another_{key}"] = len(p) - len(np.unique(np.round(p, 3), axis=0))
    info |= shape_error(real_off, drawn_off)
    if len(drawn_off) == len(real_off):
        own = np.linalg.norm(drawn_off - real_off, axis=1)
        info["drawn_to_own_real"] = {"mean": round(float(own.mean()), 3), "max": round(float(own.max()), 3)}
    return real, drawn, phase, info


def overflow(count: int, shown: int | None = None, spacing_factor: float = 1.0) -> dict:
    """What the lane's edge holds back with the squad in the middle and pressed against the wall."""
    out = {}
    for where, x in (("centre", 0.0), ("wall", LANE_HALF)):
        info = layout(count, shown, spacing_factor, x)[3]
        out[where] = {k: info[k] for k in ("squad_x", "overflow_real_m", "pushed_in_real", "inside_another_real", "overflow_drawn_m", "pushed_in_drawn", "inside_another_drawn")}
    return out


def churn(at_300: int, at_30: float = 1.0, first: int = 300, last: int = 200) -> dict:
    """Kills the army one by one with the drawn count and the small-squad spacing following their
    rules, and follows every figure by its grid point. 'mean move' is the critic's measure: mean
    distance after the cheapest old-to-new match, for the drawn and for the real formation."""
    from scipy.optimize import linear_sum_assignment

    def match(a, b):
        d = np.sqrt(((a[:, None] - b[None]) ** 2).sum(-1))
        return float(d[linear_sum_assignment(d)].mean())

    figures = lambda n: representative(n, drawn_count(n, at_300)) * small_spread(n, at_30)  # noqa: E731
    removed, moved, matched, real_matched = [], [], [], []
    old, old_real = figures(first), slots(first)
    for n in range(first - 1, last - 1, -1):
        new, new_real = figures(n), slots(n)
        removed.append(len(old) - len(new))
        moved.append(float(np.linalg.norm(new - old[: len(new)], axis=1).max()))
        matched.append(match(new, old))
        real_matched.append(match(new_real, old_real))
        old, old_real = new, new_real
    return {"from": first, "to": last, "deaths": len(removed), "figures_removed_per_death_max": max(removed), "figures_removed_total": sum(removed),
            "largest_move_of_a_remaining_figure_mm": round(max(moved) * 1000, 1), "steps_with_mean_move_over_0.1_m": sum(m > 0.1 for m in matched),
            "same_for_the_real_formation": sum(m > 0.1 for m in real_matched)}


def nearest(a: np.ndarray, b: np.ndarray) -> dict:
    """Distance from every point of a to the nearest point of b, in metres."""
    d = np.sqrt(((a[:, None, :] - b[None, :, :]) ** 2).sum(axis=2)).min(axis=1)
    return {"mean": round(float(d.mean()), 4), "p95": round(float(np.percentile(d, 95)), 4), "max": round(float(d.max()), 4),
            "over_0.2_m": int((d > 0.2).sum()), "over_0.3_m": int((d > 0.3).sum())}


# --- camera ----------------------------------------------------------------------------------
class Camera:
    """battle_camera.gd with the pitch as a parameter: rest_for, pull_for, and a projection."""

    def __init__(self, size: tuple[int, int], pitch: float = GAME_PITCH) -> None:
        self.size, self.pitch = size, pitch
        self.tan_x = math.tan(math.radians(FOV * 0.5))
        self.tan_y = self.tan_x * size[1] / size[0]
        p = math.radians(pitch)
        self.right = np.array([1.0, 0.0, 0.0])
        self.up = np.array([0.0, math.cos(p), -math.sin(p)])
        self.back = np.array([0.0, math.sin(p), math.cos(p)])
        self.depth = REST_HALF_WIDTH / self.tan_x
        below = (SQUAD_SCREEN_Y * 2.0 - 1.0) * self.tan_y
        self.rest = self.back * self.depth + self.up * self.depth * below
        self.pull = 0.0

    @property
    def origin(self) -> np.ndarray:
        return self.rest + self.back * self.pull

    def pull_for(self, rear_z: float, half_width: float) -> float:
        d = np.array([0.0, 0.0, rear_z + BODY_PAD]) - self.rest
        depth, up = -(d @ self.back), d @ self.up
        need_down = -up / ((BOTTOM_LIMIT * 2.0 - 1.0) * self.tan_y) - depth
        need_side = (half_width + BODY_PAD) / (SIDE_LIMIT * self.tan_x) - depth
        return max(need_down, need_side, 0.0)

    def pull_to(self, real: np.ndarray, spacing_factor: float = 1.0) -> float:
        """The game frames the real formation, however many are drawn; one shown wider apart needs the
        camera further back by the same factor. The lane's edge bounds the width either way."""
        half = min(float(np.abs(real[:, 0]).max()) * spacing_factor, LANE_HALF - UNIT_RADIUS)
        return self.pull_for(float(real[:, 1].max()) * spacing_factor, half)

    def project(self, pts) -> np.ndarray:
        """Game points (n, 3) to (pixel x, pixel y from the top, depth)."""
        d = np.atleast_2d(np.asarray(pts, float)) - self.origin
        depth = -(d @ self.back)
        x = d @ self.right / (depth * self.tan_x)
        y = d @ self.up / (depth * self.tan_y)
        return np.stack([(x + 1) * 0.5 * self.size[0], (1 - y) * 0.5 * self.size[1], depth], axis=1)

    def matrix(self):
        """Blender camera matrix rows."""
        def b(v):
            return (-v[0], v[2], v[1])
        r, u, k, o = b(self.right), b(self.up), b(self.back), b(self.origin)
        return [(r[i], u[i], k[i], o[i]) for i in range(3)] + [(0.0, 0.0, 0.0, 1.0)]


def check() -> None:
    cam = Camera((720, 1280))
    # battle.tscn stores the resting transform of a 9:16 screen: (0, 11.72, 6.7).
    assert abs(cam.rest[1] - 11.72) < 0.01 and abs(cam.rest[2] - 6.70) < 0.01, cam.rest
    for size in ((720, 1280), (1080, 2316)):
        for pitch in (32, 40, 48, 55):
            c = Camera(size, pitch)
            px = c.project([(0, 0, 0), (5.8, 0, 0), (-5.8, 0, 0)])
            assert abs(px[0, 1] / size[1] - 0.81) < 1e-9 and abs(px[1, 0] - size[0]) < 1e-6 and abs(px[2, 0]) < 1e-6
    print("camera check ok: rest", np.round(cam.rest, 3), "front row at 0.81, +-5.8 m at the edges")
    for n in (1, 10, 30, 100, 300):
        s = slots(n)
        half, rear = np.abs(s[:, 0]).max(), s[:, 1].max()
        print(n, "half", round(half, 3), "rear", round(rear, 3), "pull",
              [round(Camera((720, 1280), p).pull_for(rear, half), 2) for p in (32, 40, 48, 55)])
    assert [len(slots(300)), front_row(slots(300))[0]] == [300, 5]
    wall = overflow(300)["wall"]
    assert abs(wall["squad_x"] - 2.51) < 0.005 and wall["pushed_in_real"] == 64, wall  # what squad_sim.gd gives
    for k in (200, 150, 120, 100, 75):
        real, drawn, _, info = layout(300, k)
        assert abs(drawn[:, 0].mean()) < 0.02 * SPACING * k, "left-right balance"
        print(f"300 real, {k} drawn: spacing {info['grid_spacing_m']} m, front edge off by mean {info['front_edge_error_mean_m']} max {info['front_edge_error_max_m']} m, "
              f"front row {info['front_row_real']} -> {info['front_row_drawn']}, outline {info['outline_error_mean_m']} max {info['outline_error_max_m']}, "
              f"real soldier to nearest figure {nearest(real, drawn)}")
        print("   overflow", overflow(300, k))
        for c in (churn(k), churn(k, 1.3, 300, 31)):
            print("   churn", c)
            assert c["figures_removed_per_death_max"] <= 1 and c["steps_with_mean_move_over_0.1_m"] == 0 and c["largest_move_of_a_remaining_figure_mm"] < 60
    print("rule:", {k: {n: drawn_count(n, k) for n in (10, 30, 45, 60, 100, 150, 200, 300)} for k in (120, 150, 200)})
    best = centre_search()
    print("grid centre search, best three (score, centre x, centre z in rows):", best[:3])


def centre_search() -> list:
    """Scores 24 grid centres over several army sizes on outline, front edge and front row."""
    cases = [(300, 200), (300, 150), (300, 120), (300, 100), (300, 75), (200, 106), (200, 87), (150, 83), (100, 61), (100, 53)]
    out = []
    for cx in (0.0, 0.5):
        for step in range(12):  # a whole row further is the same grid again, mirrored
            score = 0.0
            for n, k in cases:
                pts = np.array([p[2:] for p in _lattice(k * 3)]) - (cx, step / 12 * ROW)
                pts = pts[np.argsort(np.round((pts**2).sum(1), 6), kind="stable")][:k] * SPACING * math.sqrt(n / k)
                real = hex_points(SPACING, n)
                e = shape_error(real - (0, real[:, 1].min()), pts - (0, real[:, 1].min()))
                score += (e["outline_error_mean_m"] + 0.3 * e["outline_error_max_m"] + e["front_edge_error_mean_m"] + 0.4 * e["front_edge_error_max_m"]
                          + 0.3 * abs(e["front_row_real"][1] - e["front_row_drawn"][1])) / len(cases)
            out.append((round(score, 3), cx, round(step / 12, 2)))
    return sorted(out)


if __name__ == "__main__":
    check()
