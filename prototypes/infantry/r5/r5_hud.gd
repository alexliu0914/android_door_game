extends PanelContainer
## The numbers of the R5 preview. Frame times are collected every frame without allocating; the
## text is written a few times a second.

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")

const EVERY_SECONDS := 0.4
## The last five seconds at 120 FPS.
const SAMPLES := 600
const FONT_SIZE := 24
const MODES: Array[String] = ["Baseline", "C2", "C4"]
const ENVS: Array[String] = ["正式跑道", "海島跑道"]
const UNKNOWN := "—"

var _stage: Stage
var _text: Label
var _stats := Stats.new(SAMPLES)
var _last_tick: int = 0
var _since: float = 0.0
## What the model costs, read once per model and texture size: it opens the imported files.
var _cost := {}
var _cost_of := Vector2i(-1, -1)


func setup(stage: Stage) -> void:
	_stage = stage
	_text = Kit.label("", FONT_SIZE)
	_text.add_theme_constant_override("line_spacing", 1)
	add_child(_text)
	# Touches go through to the squad.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", Kit.box(Color(0.03, 0.05, 0.08, 0.6), 14.0, 12.0))


## The app was away or something heavy was loaded: start counting afresh.
func forget() -> void:
	_stats.clear()
	_last_tick = 0


func tick(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_tick > 0:
		_stats.add((now - _last_tick) / 1000.0)
	_last_tick = now
	_since += delta
	if _since >= EVERY_SECONDS and visible:
		write()


func write() -> void:
	_since = 0.0
	_text.text = Kit.plain("\n".join(lines(_stats.summary())))


func lines(times: Dictionary) -> PackedStringArray:
	var s := _stage
	var frame := s.army.frame
	var cost := _model_cost()
	var out := PackedStringArray()
	out.append("%s　%s　%s" % [Models.LABELS[s.model], MODES[s.army.mode()], ENVS[s.env]])
	out.append("真實 %d 人　畫出 %d 人" % [s.army.real_count(), frame.figure_count])
	out.append_array(_timing(times))
	var seen := Stats.drawn(get_viewport())
	out.append("draw calls %d（介面另 %d）　三角面 %s" % [seen.x, seen.z, _thousands(seen.y)])
	out.append(
		(
			"士兵 %d 面 / %d 頂點　共 %s 頂點"
			% [cost["triangles"], cost["vertices"], _thousands(cost["vertices"] * s.troops.drawn)]
		)
	)
	var textures := int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	out.append(
		"動畫貼圖 %s　士兵貼圖 %s　全部貼圖 %s" % [_bytes(cost["bones"]), _bytes(cost["maps"]), _bytes(textures)]
	)
	var free: int = OS.get_memory_info().get("available", -1)
	var smooth := Stats.MSAA_NAMES[get_viewport().msaa_3d]
	out.append("可用記憶體 %s　程式 %.1f ms　反鋸齒 %s" % [_bytes(free), s.step_usec / 1000.0, smooth])
	if s.plan.mode == Rules.Mode.C4 and s.view == Stage.View.GAME:
		var at := s.plan.plan
		var values := [at.pitch, at.requested, at.applied, at.reachable]
		out.append("鏡頭 %.0f 度　要求 ×%.2f　實際 ×%.2f　最高 ×%.2f" % values)
	if s.overlay.visible:
		out.append("位置誤差　平均 %.2f m　最大 %.2f m" % [s.overlay.error.x, s.overlay.error.y])
		out.append("橘：真實士兵　藍：畫出的士兵")
	return out


func _timing(times: Dictionary) -> PackedStringArray:
	var hz := DisplayServer.screen_get_refresh_rate()
	var screen := "%.0f" % hz if hz > 0.0 else UNKNOWN
	if times["frames"] == 0:
		return ["FPS %s　螢幕 %s Hz" % [UNKNOWN, screen], "幀時間 %s" % UNKNOWN]
	return [
		"FPS 平均 %.0f　最低 %.0f　螢幕 %s Hz" % [times["mean"], times["lowest"], screen],
		"幀時間 ms　P50 %.1f　P95 %.1f　P99 %.1f" % [times["p50"], times["p95"], times["p99"]],
	]


func _model_cost() -> Dictionary:
	var key := Vector2i(_stage.model, int(_stage.half_textures))
	if key == _cost_of:
		return _cost
	_cost_of = key
	if _stage.troops.shows_r5():
		var stats := _stage.troops.r5().stats()
		_cost = {
			"triangles": stats["triangles"],
			"vertices": stats["vertices"],
			"bones": stats["bone_texture_bytes"],
			"maps": stats["texture_bytes"],
		}
		return _cost
	var mesh := _stage.troops.r2().multimesh.mesh as ArrayMesh
	_cost = {
		"triangles": mesh.surface_get_array_index_len(0) / 3,
		"vertices": mesh.surface_get_array_len(0),
		"bones": -1,
		"maps": -1,
	}
	return _cost


static func _thousands(n: int) -> String:
	return "%d" % n if n < 10000 else "%.1f 萬" % (n / 10000.0)


static func _bytes(n: int) -> String:
	if n < 0:
		return UNKNOWN
	if n < 1024 * 1024:
		return "%d KB" % (n / 1024)
	if n < 1024 * 1024 * 1024:
		return "%.1f MB" % (n / 1048576.0)
	return "%.1f GB" % (n / 1073741824.0)
