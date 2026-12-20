extends Node3D
## The P4-A6.0 art prototype screen: the preview stage plus a touch panel to switch model,
## quality, army size, scale, view, lighting, animation and shadows, and a readout of what the
## renderer reports. Stands apart from the game: it is not reachable from scenes/main.tscn and is
## left out of the game's APK (export_presets.cfg excludes prototypes/).

const Stage := preload("res://prototypes/infantry/infantry_stage.gd")
const COUNTS: Array[int] = [1, 10, 30, 100, 150, 300]
const SCALES: Array[float] = [1.0, 0.9, 0.85, 0.8]
const MODEL_LABELS: Array[String] = ["R2", "R1", "舊方塊"]
const QUALITY_LABELS: Array[String] = ["Lite", "Standard", "High (R1)"]
const VIEW_LABELS: Array[String] = ["遊戲相機", "正面", "側面", "背面"]
const LIGHT_LABELS: Array[String] = ["光照 A", "光照 B", "光照 C"]
const ANIM_LABELS: Array[String] = ["站立", "跑步", "射擊", "跑步射擊"]
const FONT_SIZE := 28
## Frame times kept for the percentiles: about five seconds at 60 FPS.
const SAMPLE_COUNT := 300

var _samples := PackedFloat64Array()
var _sample_at: int = 0
var _since_readout: float = 0.0
var _panel: Control
var _readout: Label
var _layer: CanvasLayer
var _shadow_button: Button

@onready var _stage: Stage = $Stage


func _ready() -> void:
	_layer = CanvasLayer.new()
	add_child(_layer)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	for side: String in ["left", "top", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	_layer.add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	_readout = Label.new()
	_readout.add_theme_font_size_override("font_size", 26)
	_readout.add_theme_constant_override("outline_size", 6)
	_readout.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	var top := HBoxContainer.new()
	column.add_child(top)
	var toggle := _button("選單", true, true)
	toggle.toggled.connect(func(on: bool) -> void: _panel.visible = on)
	top.add_child(toggle)
	var hide_all := _button("隱藏全部（點畫面恢復）", false, false)
	hide_all.pressed.connect(set_ui_visible.bind(false))
	top.add_child(hide_all)
	_panel = VBoxContainer.new()
	column.add_child(_panel)
	column.add_child(_readout)
	_build_rows()


## With everything hidden nothing is left to press, so any touch brings the panel back.
func _input(event: InputEvent) -> void:
	if _layer.visible:
		return
	var touched := event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed
	var clicked := event is InputEventMouseButton and (event as InputEventMouseButton).pressed
	if touched or clicked:
		set_ui_visible(true)
		get_viewport().set_input_as_handled()


func set_ui_visible(on: bool) -> void:
	_layer.visible = on


func ui_visible() -> bool:
	return _layer.visible


func stage() -> Stage:
	return _stage


func _build_rows() -> void:
	_choice_row(MODEL_LABELS, 0, func(i: int) -> void: _stage.model = i as Stage.Model)
	_choice_row(QUALITY_LABELS, _stage.quality, func(i: int) -> void: _stage.set_quality(i))
	var counts: Array[String] = []
	for c in COUNTS:
		counts.append("%d" % c)
	_choice_row(counts, 2, func(i: int) -> void: _stage.set_count(COUNTS[i]))
	var scales: Array[String] = []
	for s in SCALES:
		scales.append("×%.2f" % s)
	_choice_row(scales, 0, func(i: int) -> void: _stage.model_scale = SCALES[i])
	_choice_row(VIEW_LABELS, 0, func(i: int) -> void: _stage.set_view(i))
	_choice_row(LIGHT_LABELS, 0, _pick_lighting)
	_choice_row(ANIM_LABELS, 0, func(i: int) -> void: _stage.anim = i as Stage.Anim)
	var row := _row()
	_shadow_button = _toggle(row, "腳底陰影", false, func(on: bool) -> void: _stage.shadow = on)
	_toggle(row, "頂點動畫", true, func(on: bool) -> void: _stage.set_animated(on))
	_toggle(row, "左右移動", false, func(on: bool) -> void: _stage.sway = on)
	_toggle(row, "窄白條", false, func(on: bool) -> void: _stage.narrow_stripe = on)
	row = _row()
	var hit := _button("受擊閃光", false, false)
	hit.pressed.connect(func() -> void: _stage.flash())
	row.add_child(hit)
	var lose := _button("損失 10 人", false, false)
	lose.pressed.connect(func() -> void: _stage.remove_scattered(10))
	row.add_child(lose)
	var turn := _button("旋轉 45°", false, false)
	turn.pressed.connect(func() -> void: _stage.orbit.x = fposmod(_stage.orbit.x + 45.0, 360.0))
	row.add_child(turn)


## Lighting C switches the contact shadows on and the others switch them off; the button follows.
func _pick_lighting(index: int) -> void:
	_stage.set_lighting(index)
	_shadow_button.set_pressed_no_signal(_stage.shadow)


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	_panel.add_child(row)
	return row


func _button(text: String, toggle: bool, pressed: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = toggle
	button.button_pressed = pressed
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 72)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	return button


func _choice_row(labels: Array[String], chosen: int, pick: Callable) -> void:
	var row := _row()
	var group := ButtonGroup.new()
	for i in labels.size():
		var button := _button(labels[i], true, i == chosen)
		button.button_group = group
		button.pressed.connect(pick.bind(i))
		row.add_child(button)


func _toggle(row: HBoxContainer, text: String, on: bool, apply: Callable) -> Button:
	var button := _button(text, true, on)
	button.toggled.connect(apply)
	row.add_child(button)
	return button


func _process(delta: float) -> void:
	if _samples.size() < SAMPLE_COUNT:
		_samples.append(delta * 1000.0)
	else:
		_samples[_sample_at] = delta * 1000.0
		_sample_at = (_sample_at + 1) % SAMPLE_COUNT
	_since_readout += delta
	if _since_readout >= 0.5:
		_since_readout = 0.0
		_readout.text = _readout_text()


func _readout_text() -> String:
	var sorted := _samples.duplicate()
	sorted.sort()
	var tris := _stage.current_mesh().get_faces().size() / 3
	var timing := (
		"%d FPS   幀時間 ms  P50 %.1f  P95 %.1f  P99 %.1f"
		% [
			Engine.get_frames_per_second(),
			TimingStats.percentile(sorted, 0.5),
			TimingStats.percentile(sorted, 0.95),
			TimingStats.percentile(sorted, 0.99),
		]
	)
	var drawn := (
		"draw calls %d   三角面 %d   緩衝填寫 %d µs"
		% [
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			_stage.fill_usec,
		]
	)
	var shown := (
		"%s %s：%d 面 × %d 人   縮放 %.2f"
		% [
			MODEL_LABELS[_stage.model],
			QUALITY_LABELS[_stage.quality],
			tris,
			_stage.soldier_count(),
			_stage.model_scale,
		]
	)
	return "\n".join([timing, drawn, shown, RenderingServer.get_video_adapter_name()])
