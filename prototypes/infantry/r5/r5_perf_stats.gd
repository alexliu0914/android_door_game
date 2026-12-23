extends RefCounted
## Frame times in milliseconds and what they amount to. A fixed ring of samples: add() costs
## nothing to collect, the sorting happens only when somebody asks.
## The lowest FPS is that of the worst whole second, not of the single longest frame: one slow
## frame shows in P99 and the longest time instead.

const TARGET_MEAN := 60.0
const TARGET_LOWEST := 50.0
const TARGET_P95 := 20.0
## Judged as the table prints them, whole FPS and tenths of a millisecond: a screen that runs at 60
## Hz really shows 59.9 or so and would fail without having missed a frame.
const MSAA_NAMES: Array[String] = ["關", "2×", "4×", "8×"]
const FPS_STEP := 1.0
const MS_STEP := 0.1

var _times := PackedFloat64Array()
var _count: int = 0
var _next: int = 0


func _init(capacity: int = 600) -> void:
	_times.resize(capacity)


func clear() -> void:
	_count = 0
	_next = 0


func size() -> int:
	return _count


func add(milliseconds: float) -> void:
	_times[_next] = milliseconds
	_next = (_next + 1) % _times.size()
	_count = mini(_count + 1, _times.size())


## mean, lowest (FPS), p50, p95, p99, longest (ms), frames. All 0 without samples.
func summary() -> Dictionary:
	if _count == 0:
		return {
			"mean": 0.0,
			"lowest": 0.0,
			"p50": 0.0,
			"p95": 0.0,
			"p99": 0.0,
			"longest": 0.0,
			"frames": 0,
		}
	var in_order := _in_order()
	var total := 0.0
	for t in in_order:
		total += t
	var sorted := in_order.duplicate()
	sorted.sort()
	return {
		"mean": _count * 1000.0 / maxf(total, 0.001),
		"lowest": lowest_fps(in_order),
		"p50": TimingStats.percentile(sorted, 0.5),
		"p95": TimingStats.percentile(sorted, 0.95),
		"p99": TimingStats.percentile(sorted, 0.99),
		"longest": sorted[_count - 1],
		"frames": _count,
	}


## FPS of the worst stretch of at least one second; of everything when it is shorter.
static func lowest_fps(times: PackedFloat64Array) -> float:
	var out := INF
	var first := 0
	var span := 0.0
	for last in times.size():
		span += times[last]
		while span - times[first] >= 1000.0:
			span -= times[first]
			first += 1
		if span >= 1000.0:
			out = minf(out, (last - first + 1) * 1000.0 / span)
	if out < INF:
		return out
	return times.size() * 1000.0 / maxf(span, 0.001)


## Draw calls and triangles of the last frame: x and y of the scene alone, z the panels' calls.
static func drawn(viewport: Viewport) -> Vector3i:
	var rid := viewport.get_viewport_rid()
	var scene := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE
	var panels := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS
	var calls := RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME
	var triangles := RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME
	return Vector3i(
		RenderingServer.viewport_get_render_info(rid, scene, calls),
		RenderingServer.viewport_get_render_info(rid, scene, triangles),
		RenderingServer.viewport_get_render_info(rid, panels, calls)
	)


static func mean_passes(result: Dictionary) -> bool:
	return snappedf(result["mean"], FPS_STEP) >= TARGET_MEAN


static func lowest_passes(result: Dictionary) -> bool:
	return snappedf(result["lowest"], FPS_STEP) >= TARGET_LOWEST


static func p95_passes(result: Dictionary) -> bool:
	return snappedf(result["p95"], MS_STEP) <= TARGET_P95


static func passes(result: Dictionary) -> bool:
	return mean_passes(result) and lowest_passes(result) and p95_passes(result)


func _in_order() -> PackedFloat64Array:
	if _count < _times.size():
		return _times.slice(0, _count)
	return _times.slice(_next) + _times.slice(0, _next)
