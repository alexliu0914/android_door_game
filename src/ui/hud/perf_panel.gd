class_name PerfPanel
extends PanelContainer
## Live performance readout shown in the stress scenario (release and debug) and inside the
## debug menu: FPS, sim time per step, view time per frame, entity counts, and the 60-second
## measurement of TEST_PLAN.md 5.2.

var _monitor: PerfMonitor
var _world: SimWorld
var _live: Label
var _counts: Label
var _measure: Label
var _build: Label


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.6)
	style.set_content_margin_all(20)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	add_child(box)
	_live = UiKit.label("", 32)
	_counts = UiKit.label("", 32)
	_measure = UiKit.label("", 32)
	_measure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_measure.custom_minimum_size = Vector2(900, 0)
	_build = UiKit.label("", 28)
	for l in [_live, _counts, _measure, _build]:
		box.add_child(l)
	var again := UiKit.button("重新量測", 32)
	again.pressed.connect(_reset_measurement)
	box.add_child(again)


func _reset_measurement() -> void:
	# Unbound when data validation failed at startup; the debug menu still opens then.
	if _monitor != null:
		_monitor.reset()


func bind(monitor: PerfMonitor, world: SimWorld) -> void:
	_monitor = monitor
	_world = world


func refresh() -> void:
	if _monitor == null or _world == null:
		return
	var m := _monitor
	_live.text = (
		"FPS %d   模擬 %.2f ms/步（最大 %.2f）\n繪製 %.2f ms/幀   每幀 %.1f 步"
		% [roundi(m.fps), m.sim_ms, m.sim_max_ms, m.render_ms, m.steps_per_frame]
	)
	_counts.text = (
		"士兵 %d   敵人 %d   子彈 %d"
		% [_world.soldier_count, _world.enemy_count, _world.projectile_count]
	)
	# The 60-second measurement only means something in the stress scenario.
	_measure.visible = _world.mode == RunConfig.Mode.STRESS
	_measure.text = measurement_text(m)
	_build.text = (
		"v%s  %s 建置  seed %d"
		% [
			ProjectSettings.get_setting("application/config/version", "?"),
			"debug" if OS.is_debug_build() else "release",
			_world.run_seed,
		]
	)


static func measurement_text(m: PerfMonitor) -> String:
	match m.stage:
		PerfMonitor.Stage.WARMUP:
			return "暖機中，%d 秒後開始量測" % ceili(PerfMonitor.WARMUP_SECONDS - m.stage_elapsed)
		PerfMonitor.Stage.MEASURING:
			return "量測中 %d / %d 秒，請勿操作" % [floori(m.stage_elapsed), PerfMonitor.MEASURE_SECONDS]
	return (
		"60 秒結果：平均 %.1f FPS  最低 %d FPS\n模擬每步 中位數 %.2f ms  P95 %.2f ms\n繪製每幀 %.2f ms"
		% [
			m.result_avg_fps,
			floori(m.result_min_fps),
			m.result_sim_median_ms,
			m.result_sim_p95_ms,
			m.result_render_ms,
		]
	)
