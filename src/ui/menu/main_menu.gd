class_name MainMenu
extends CanvasLayer
## The main menu (P3-5, GAME_DESIGN.md 11), MVP version: start and settings, with the version in
## the bottom-left corner inside the safe area.

signal start_requested
signal settings_requested

const BACKGROUND := Color(0.1, 0.14, 0.22)

var _version: Label
var _margin: MarginContainer


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = BACKGROUND
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 40)
	center.add_child(box)
	var title := UiKit.label("戰力進化", 120)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var subtitle := UiKit.label("Battle Evolution", 44)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	box.add_child(_button("開始", start_requested))
	box.add_child(_button("設定", settings_requested))
	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)
	_version = UiKit.label(version_text(), 32)
	_version.size_flags_vertical = Control.SIZE_SHRINK_END
	_version.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_margin.add_child(_version)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


## "v0.1.0" from project.godot, the version's only source (CLAUDE.md 5).
static func version_text() -> String:
	return "v%s" % ProjectSettings.get_setting("application/config/version", "?")


func version_label() -> String:
	return _version.text


func _button(text: String, pressed: Signal) -> Button:
	var b := UiKit.button(text, 56)
	b.custom_minimum_size = Vector2(560, 140)
	b.pressed.connect(func() -> void: pressed.emit())
	return b


func _apply_safe_area() -> void:
	var vp := get_viewport()
	_margin.add_theme_constant_override("margin_left", UiKit.safe_left(vp) + 32)
	_margin.add_theme_constant_override("margin_bottom", UiKit.safe_bottom(vp) + 32)
