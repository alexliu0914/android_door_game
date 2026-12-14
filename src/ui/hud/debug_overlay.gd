class_name DebugOverlay
extends CanvasLayer
## Shows the build version and FPS, kept inside the display's safe area so notches and
## punch-hole cameras do not cover it.

const REFRESH_SECONDS := 0.25

var _elapsed: float = 0.0

@onready var _margin: MarginContainer = $Margin
@onready var _label: Label = $Margin/Label


static func format_status(version: String, fps: float) -> String:
	return "v%s   %d FPS" % [version, roundi(fps)]


func _ready() -> void:
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	_refresh()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= REFRESH_SECONDS:
		_elapsed = 0.0
		_refresh()


func _refresh() -> void:
	var version := str(ProjectSettings.get_setting("application/config/version", "?"))
	_label.text = format_status(version, Engine.get_frames_per_second())


func _apply_safe_area() -> void:
	var window_size := Vector2(DisplayServer.window_get_size())
	if window_size.y <= 0.0:
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var to_viewport := get_viewport().get_visible_rect().size.y / window_size.y
	_margin.add_theme_constant_override("margin_top", int(safe.position.y * to_viewport))
