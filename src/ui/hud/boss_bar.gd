class_name BossBar
extends Control
## The boss's health bar at the top of the HUD during the boss fight (GAME_DESIGN.md 11): its
## name above a bar with a tick at every phase threshold, so the player sees how far the next
## phase is. Drawn with _draw, and redrawn only when the fill changes.

const BAR_HEIGHT := 36.0
const NAME_SIZE := 36
const BACK := Color(0.08, 0.08, 0.1, 0.85)
const FILL := Color(0.9, 0.2, 0.25)
const MARK := Color(1.0, 0.95, 0.8)
const MARK_WIDTH := 4.0

## 0..1 of the boss's hit points left.
var fill: float = 1.0
## Phase thresholds as fractions of the bar, one tick each.
var marks := PackedFloat32Array()

var _name: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = UiKit.label("", NAME_SIZE)
	add_child(_name)
	custom_minimum_size = Vector2(0.0, NAME_SIZE * 1.4 + BAR_HEIGHT)


## enraged: the fight ran past its time limit and the boss is speeding up.
func show_boss(
	display_name: String, hp_fraction: float, thresholds: PackedFloat32Array, enraged: bool = false
) -> void:
	_name.text = display_name + ("  狂暴" if enraged else "")
	var clamped := clampf(hp_fraction, 0.0, 1.0)
	if clamped != fill or thresholds != marks:
		fill = clamped
		marks = thresholds
		queue_redraw()


func boss_name() -> String:
	return _name.text


func _draw() -> void:
	var top := size.y - BAR_HEIGHT
	draw_rect(Rect2(0.0, top, size.x, BAR_HEIGHT), BACK)
	draw_rect(Rect2(0.0, top, size.x * fill, BAR_HEIGHT), FILL)
	for m in marks:
		var x := size.x * m - MARK_WIDTH * 0.5
		draw_rect(Rect2(x, top - 6.0, MARK_WIDTH, BAR_HEIGHT + 12.0), MARK)
