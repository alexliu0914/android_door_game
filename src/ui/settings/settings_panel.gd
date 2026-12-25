class_name SettingsPanel
extends CanvasLayer
## Settings screen (P3-5): drag sensitivity, volume, vibration, damage numbers and picture quality
## (P4-A6.1). Writes
## straight into the GameSettings it was opened with; whoever owns them applies the change.
## Numbers step with − and + buttons, not sliders: project.godot turns mouse emulation from
## touch off (the battle drag would count twice), and a slider only listens to the mouse, so on
## the phone it could not be moved. Buttons take the finger.

signal closed

const ROW_FONT := 40
const SENSITIVITY_STEP := 0.1
const VOLUME_STEP := 0.1

var _settings: GameSettings
var _sensitivity_label: Label
var _volume_label: Label
var _vibration: CheckButton
var _numbers: CheckButton
var _quality: Button


func _ready() -> void:
	layer = 15
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.07, 0.1, 0.95)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(820, 0)
	box.add_theme_constant_override("separation", 28)
	center.add_child(box)
	var title := UiKit.label("設定", 88)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_sensitivity_label = UiKit.label("", ROW_FONT)
	box.add_child(_stepper(_sensitivity_label, "Sensitivity", _step_sensitivity))
	_volume_label = UiKit.label("", ROW_FONT)
	box.add_child(_stepper(_volume_label, "Volume", _step_volume))
	_vibration = _toggle("震動", func(on: bool) -> void: _settings.vibration = on)
	box.add_child(_vibration)
	_numbers = _toggle("傷害數字", func(on: bool) -> void: _settings.damage_numbers = on)
	box.add_child(_numbers)
	_quality = UiKit.button("", ROW_FONT)
	_quality.name = "Quality"
	_quality.custom_minimum_size = Vector2(0, 112)
	_quality.pressed.connect(_switch_quality)
	box.add_child(_quality)
	var back := UiKit.button("返回", 48)
	back.pressed.connect(close)
	box.add_child(back)
	visible = false


func open(settings: GameSettings) -> void:
	_settings = settings
	_vibration.set_pressed_no_signal(settings.vibration)
	_numbers.set_pressed_no_signal(settings.damage_numbers)
	_refresh_labels()
	visible = true


func close() -> void:
	visible = false
	closed.emit()


static func sensitivity_text(v: float) -> String:
	return "靈敏度 %s×" % TextFormat.trim(v)


static func quality_text(quality: GameSettings.Quality) -> String:
	return "畫質：高畫質" if quality == GameSettings.Quality.HIGH else "畫質：效能模式"


static func volume_text(v: float) -> String:
	return "音量 %d%%" % roundi(v * 100.0)


## GameSettings clamps both values to their range.
func _step_sensitivity(direction: int) -> void:
	_settings.sensitivity = snappedf(_settings.sensitivity + direction * SENSITIVITY_STEP, 0.01)
	_refresh_labels()


func _step_volume(direction: int) -> void:
	_settings.master_volume = snappedf(_settings.master_volume + direction * VOLUME_STEP, 0.01)
	_refresh_labels()


func _switch_quality() -> void:
	var high := _settings.quality == GameSettings.Quality.HIGH
	_settings.quality = GameSettings.Quality.PERFORMANCE if high else GameSettings.Quality.HIGH
	_refresh_labels()


func _refresh_labels() -> void:
	_quality.text = quality_text(_settings.quality)
	_sensitivity_label.text = sensitivity_text(_settings.sensitivity)
	_volume_label.text = volume_text(_settings.master_volume)


## One row: the value's label, then − and + buttons named <prefix>Down and <prefix>Up.
func _stepper(label: Label, prefix: String, on_step: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	for entry: Array in [["Down", "−", -1], ["Up", "+", 1]]:
		var b := UiKit.button(entry[1], 56)
		b.name = prefix + entry[0]
		b.custom_minimum_size = Vector2(140, 112)
		var direction: int = entry[2]
		b.pressed.connect(func() -> void: on_step.call(direction))
		row.add_child(b)
	return row


func _toggle(text: String, on_toggled: Callable) -> CheckButton:
	var b := CheckButton.new()
	b.text = text
	b.add_theme_font_size_override("font_size", ROW_FONT)
	b.focus_mode = Control.FOCUS_NONE
	b.toggled.connect(on_toggled)
	return b
