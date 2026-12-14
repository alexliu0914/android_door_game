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


## Replaces the status line with a fatal message, e.g. invalid data at startup.
func show_error(message: String) -> void:
	set_process(false)
	_label.text = message
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _refresh() -> void:
	var version := str(ProjectSettings.get_setting("application/config/version", "?"))
	_label.text = format_status(version, Engine.get_frames_per_second())


func _apply_safe_area() -> void:
	_margin.add_theme_constant_override("margin_top", UiKit.safe_top(get_viewport()) + 32)
