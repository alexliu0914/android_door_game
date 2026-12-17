class_name BossBar
extends Control
## The boss's health bar at the top of the HUD during the boss fight (GAME_DESIGN.md 11): its
## name above a bar with a tick at every phase threshold, so the player sees how far the next
## phase is. Drawn with _draw, and redrawn only when what it shows changes. P4-A2: the fill turns
## orange in 激怒 and deep red in 狂暴, the name says which; under the time pressure the bar's
## frame pulses red (no text), and once fully enraged the name reads 極限狂暴.

const BAR_HEIGHT := 36.0
const NAME_SIZE := 36
const BACK := Color(0.08, 0.08, 0.1, 0.85)
## Fill per health phase: normal, 激怒, 狂暴.
const FILLS: Array[Color] = [Color(0.9, 0.2, 0.25), Color(1.0, 0.5, 0.1), Color(0.62, 0.02, 0.06)]
const PHASE_NAMES: PackedStringArray = ["", "激怒", "狂暴"]
const FULL_NAME := "極限狂暴"
const MARK := Color(1.0, 0.95, 0.8)
const MARK_WIDTH := 4.0
const PRESSURE_COLOR := Color(1.0, 0.15, 0.1)
const PRESSURE_FRAME := 6.0
const PULSE_RATE := 3.0

## 0..1 of the boss's hit points left.
var fill: float = 1.0
## Phase thresholds as fractions of the bar, one tick each.
var marks := PackedFloat32Array()
var phase: int = 0
## 0 calm, rising to 1 over the time pressure's ramp.
var pressure: float = 0.0

var _name: Label
var _clock: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = UiKit.label("", NAME_SIZE)
	add_child(_name)
	custom_minimum_size = Vector2(0.0, NAME_SIZE * 1.4 + BAR_HEIGHT)


func _process(delta: float) -> void:
	if pressure > 0.0 and visible:
		_clock += delta
		queue_redraw()


func show_boss(
	display_name: String,
	hp_fraction: float,
	thresholds: PackedFloat32Array,
	p_phase: int = 0,
	p_pressure: float = 0.0,
	full: bool = false
) -> void:
	_name.text = name_text(display_name, p_phase, full)
	var clamped := clampf(hp_fraction, 0.0, 1.0)
	if clamped != fill or thresholds != marks or p_phase != phase or p_pressure != pressure:
		fill = clamped
		marks = thresholds
		phase = p_phase
		pressure = p_pressure
		queue_redraw()


## The name with the health phase's word, or 極限狂暴 past the full enrage.
static func name_text(display_name: String, p_phase: int, full: bool) -> String:
	var word := FULL_NAME if full else PHASE_NAMES[clampi(p_phase, 0, PHASE_NAMES.size() - 1)]
	return display_name + ("  " + word if not word.is_empty() else "")


func boss_name() -> String:
	return _name.text


func fill_color() -> Color:
	return FILLS[clampi(phase, 0, FILLS.size() - 1)]


func _draw() -> void:
	var top := size.y - BAR_HEIGHT
	if pressure > 0.0:
		var glow := pressure * (0.55 + 0.45 * sin(_clock * TAU * PULSE_RATE))
		var f := PRESSURE_FRAME
		draw_rect(
			Rect2(-f, top - f, size.x + 2.0 * f, BAR_HEIGHT + 2.0 * f),
			Color(PRESSURE_COLOR, clampf(glow, 0.0, 1.0))
		)
	draw_rect(Rect2(0.0, top, size.x, BAR_HEIGHT), BACK)
	draw_rect(Rect2(0.0, top, size.x * fill, BAR_HEIGHT), fill_color())
	for m in marks:
		var x := size.x * m - MARK_WIDTH * 0.5
		draw_rect(Rect2(x, top - 6.0, MARK_WIDTH, BAR_HEIGHT + 12.0), MARK)
