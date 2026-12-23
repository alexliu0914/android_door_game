extends RefCounted
## The look of the R5 preview's panels and buttons, and the rows the menu is made of. Sizes are
## pixels of the 1080 wide layout, which is 73 mm across on the owner's 6.8 inch phone: 112 high is
## 7.6 mm, Android's 48 dp.

const BUTTON_HEIGHT := 112.0
const FONT_SIZE := 30
const SMALL_FONT_SIZE := 26
const GAP := 10
## Inside a button left and right: six animation names have to fit into one row.
const SIDE_PAD := 2.0
const PANEL := Color(0.05, 0.08, 0.12, 0.82)
const PLAIN := Color(0.17, 0.23, 0.31, 0.95)
const PRESSED := Color(0.26, 0.34, 0.44, 1.0)
const CHOSEN := Color(1.0, 0.76, 0.2, 1.0)
const DISABLED := Color(0.12, 0.15, 0.2, 0.8)
const INK := Color(0.95, 0.97, 1.0)
const CHOSEN_INK := Color(0.12, 0.08, 0.0)
const WESTERN := {
	"（": " (", "）": ")", "、": ", ", "。": ". ", "，": ", ", "：": ": ", "＝": " = ", "＋": " + "
}
const DIM_INK := Color(0.55, 0.6, 0.68)

static var _wide: RegEx


## Android finds no font for a full width mark right after a Latin letter or digit and draws a box.
static func plain(text: String) -> String:
	if _wide == null:
		_wide = RegEx.create_from_string("[A-Za-z0-9%×][" + "".join(WESTERN.keys()) + "]")
	for found in _wide.search_all(text):
		var pair := found.get_string()
		text = text.replace(pair, pair[0] + WESTERN[pair[1]])
	return text


static func theme() -> Theme:
	var out := Theme.new()
	out.default_font_size = FONT_SIZE
	var states := {
		"normal": PLAIN,
		"hover": PLAIN,
		"pressed": CHOSEN,
		"hover_pressed": CHOSEN,
		"disabled": DISABLED,
		"focus": Color.TRANSPARENT,
	}
	for state: String in states:
		var look := box(states[state])
		look.content_margin_left = SIDE_PAD
		look.content_margin_right = SIDE_PAD
		out.set_stylebox(state, "Button", look)
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		out.set_color(state, "Button", INK)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		out.set_color(state, "Button", CHOSEN_INK)
	out.set_color("font_disabled_color", "Button", DIM_INK)
	out.set_color("font_color", "Label", INK)
	out.set_stylebox("panel", "PanelContainer", box(PANEL, 18.0, 16.0))
	for side: String in ["h_separation", "v_separation"]:
		out.set_constant(side, "GridContainer", GAP)
	out.set_constant("separation", "HBoxContainer", GAP)
	out.set_constant("separation", "VBoxContainer", GAP)
	return out


static func box(color: Color, radius: float = 14.0, pad: float = 10.0) -> StyleBoxFlat:
	var out := StyleBoxFlat.new()
	out.bg_color = color
	out.set_corner_radius_all(int(radius))
	out.set_content_margin_all(pad)
	return out


## `lit`: a button that can be the chosen one of its row; others only darken under the thumb.
static func button(text: String, lit: bool = false) -> Button:
	var out := Button.new()
	out.text = plain(text)
	out.toggle_mode = lit
	out.focus_mode = Control.FOCUS_NONE
	out.clip_text = true
	out.custom_minimum_size = Vector2(0.0, BUTTON_HEIGHT)
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not lit:
		out.add_theme_stylebox_override("pressed", box(PRESSED))
		out.add_theme_color_override("font_pressed_color", INK)
	return out


static func label(text: String, size: int = SMALL_FONT_SIZE) -> Label:
	var out := Label.new()
	out.text = plain(text)
	out.add_theme_font_size_override("font_size", size)
	return out


## A wrapped line of explanation.
static func note(text: String) -> Label:
	var out := label(text)
	out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	out.add_theme_color_override("font_color", Color(0.78, 0.84, 0.92))
	return out
