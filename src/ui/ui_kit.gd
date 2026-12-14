class_name UiKit
extends RefCounted
## Small factory for the code-built P1 screens, so sizes stay consistent and readable on a
## 1080-wide portrait viewport.

const FONT_SIZE := 36
const BUTTON_HEIGHT := 96


static func label(text: String, size: int = FONT_SIZE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	return l


static func button(text: String, size: int = FONT_SIZE) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, BUTTON_HEIGHT)
	b.focus_mode = Control.FOCUS_NONE
	return b


## Top inset in viewport pixels that keeps UI clear of notches and punch-hole cameras.
static func safe_top(viewport: Viewport) -> int:
	var window_size := Vector2(DisplayServer.window_get_size())
	if window_size.y <= 0.0:
		return 0
	var safe := Rect2(DisplayServer.get_display_safe_area())
	return int(safe.position.y * viewport.get_visible_rect().size.y / window_size.y)
