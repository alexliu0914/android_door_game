class_name SettingsPanel
extends CanvasLayer
## Settings screen (P3-5): drag sensitivity, volume, vibration and damage numbers. Writes
## straight into the GameSettings it was opened with; whoever owns them applies the change.

signal closed

const ROW_FONT := 40

var _settings: GameSettings
var _sensitivity: HSlider
var _sensitivity_label: Label
var _volume: HSlider
var _volume_label: Label
var _vibration: CheckButton
var _numbers: CheckButton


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
	box.add_child(_sensitivity_label)
	_sensitivity = _slider(GameSettings.SENSITIVITY_MIN, GameSettings.SENSITIVITY_MAX, 0.1)
	_sensitivity.value_changed.connect(_on_sensitivity)
	box.add_child(_sensitivity)
	_volume_label = UiKit.label("", ROW_FONT)
	box.add_child(_volume_label)
	_volume = _slider(0.0, 1.0, 0.05)
	_volume.value_changed.connect(_on_volume)
	box.add_child(_volume)
	_vibration = _toggle("震動", func(on: bool) -> void: _settings.vibration = on)
	box.add_child(_vibration)
	_numbers = _toggle("傷害數字", func(on: bool) -> void: _settings.damage_numbers = on)
	box.add_child(_numbers)
	var back := UiKit.button("返回", 48)
	back.pressed.connect(close)
	box.add_child(back)
	visible = false


func open(settings: GameSettings) -> void:
	_settings = settings
	_sensitivity.set_value_no_signal(settings.sensitivity)
	_volume.set_value_no_signal(settings.master_volume)
	_vibration.set_pressed_no_signal(settings.vibration)
	_numbers.set_pressed_no_signal(settings.damage_numbers)
	_refresh_labels()
	visible = true


func close() -> void:
	visible = false
	closed.emit()


static func sensitivity_text(v: float) -> String:
	return "靈敏度 %s×" % TextFormat.trim(v)


static func volume_text(v: float) -> String:
	return "音量 %d%%" % roundi(v * 100.0)


func _on_sensitivity(v: float) -> void:
	_settings.sensitivity = v
	_refresh_labels()


func _on_volume(v: float) -> void:
	_settings.master_volume = v
	_refresh_labels()


func _refresh_labels() -> void:
	_sensitivity_label.text = sensitivity_text(_settings.sensitivity)
	_volume_label.text = volume_text(_settings.master_volume)


func _slider(min_value: float, max_value: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.custom_minimum_size = Vector2(0, 72)
	s.focus_mode = Control.FOCUS_NONE
	return s


func _toggle(text: String, on_toggled: Callable) -> CheckButton:
	var b := CheckButton.new()
	b.text = text
	b.add_theme_font_size_override("font_size", ROW_FONT)
	b.focus_mode = Control.FOCUS_NONE
	b.toggled.connect(on_toggled)
	return b
