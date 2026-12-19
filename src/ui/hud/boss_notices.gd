class_name BossNotices
extends Control
## Short words over the boss fight (P4-A2, GAME_DESIGN.md 7, 11): 激怒！ below half health, 狂暴！
## below a quarter, 極限狂暴！ at the full enrage, each at most once a run; 完美閃避！ or 成功迴避！
## after a dodge (BOSS_DODGED); 緊急增援！ +90 when the emergency reinforcement comes (BOSS_RESCUE,
## P4-A5); and how many the reserve just spent ("預備 -32"). The words sit in
## the upper third, between the boss bar and the ground warnings, never over the army. A blow that
## crosses two thresholds comes as one phase event (BossSim.damage), so only the higher word shows.
## Presentation only: it reads events and the world's readouts.

const RAGE_WORDS := {1: "激怒！", 2: "狂暴！"}
const FULL_WORD := "極限狂暴！"
const RESCUE_WORD := "緊急增援！ +%d"
const DODGE_WORDS: PackedStringArray = ["完美閃避！", "成功迴避！"]
const BANNER_SECONDS := 1.6
const DODGE_SECONDS := 0.9
const RESERVE_SECONDS := 1.2
const BANNER_COLOR := Color(1.0, 0.45, 0.15)
const FULL_COLOR := Color(1.0, 0.15, 0.1)
const RESCUE_COLOR := Color(0.45, 1.0, 0.6)
const DODGE_COLORS: Array[Color] = [Color(1.0, 0.85, 0.25), Color(0.5, 0.9, 1.0)]
const RESERVE_COLOR := Color(1.0, 0.4, 0.35)
## Share of the screen's height the banner and the dodge word stand at.
const BANNER_AT := 0.2
const DODGE_AT := 0.28

var banner: Label
var dodge: Label
var reserve: Label

var _banner_left: float = 0.0
var _dodge_left: float = 0.0
var _reserve_left: float = 0.0
var _reserve_spent: int = 0
var _last_reserve: int = -1
## Words already shown this run (keys of RAGE_WORDS, and FULL_WORD).
var _shown := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner = _word(96)
	dodge = _word(64)
	reserve = UiKit.label("", 40)
	reserve.add_theme_color_override("font_color", RESERVE_COLOR)
	reserve.visible = false
	add_child(reserve)
	get_viewport().size_changed.connect(_place)
	_place()


func reset() -> void:
	_shown.clear()
	_banner_left = 0.0
	_dodge_left = 0.0
	_reserve_left = 0.0
	_reserve_spent = 0
	_last_reserve = -1
	banner.visible = false
	dodge.visible = false
	reserve.visible = false


func consume_events(events: SimEventBuffer) -> void:
	for i in events.count:
		match events.kind[i]:
			SimEventBuffer.Kind.BOSS_PHASE_CHANGED:
				var phase := events.ival[i]
				if RAGE_WORDS.has(phase):
					_announce(phase, RAGE_WORDS[phase], BANNER_COLOR)
			SimEventBuffer.Kind.BOSS_ENRAGED:
				if events.ival[i] == BossSim.Alert.FULL:
					_announce(FULL_WORD, FULL_WORD, FULL_COLOR)
			SimEventBuffer.Kind.BOSS_RESCUE:
				_show_banner(RESCUE_WORD % roundi(events.value[i]), RESCUE_COLOR)
			SimEventBuffer.Kind.BOSS_DODGED:
				var result := clampi(events.ival[i], 0, DODGE_WORDS.size() - 1)
				dodge.text = DODGE_WORDS[result]
				dodge.add_theme_color_override("font_color", DODGE_COLORS[result])
				_dodge_left = DODGE_SECONDS


## Follows the reserve during the boss fight: what it just spent shows for a moment.
func track_reserve(world: SimWorld) -> void:
	var now := world.reserve_count
	if world.boss.active and _last_reserve > now:
		_reserve_spent = (_reserve_spent if _reserve_left > 0.0 else 0) + _last_reserve - now
		_reserve_left = RESERVE_SECONDS
		reserve.text = "預備 -%d" % _reserve_spent
	_last_reserve = now


func _process(delta: float) -> void:
	_banner_left = maxf(_banner_left - delta, 0.0)
	_dodge_left = maxf(_dodge_left - delta, 0.0)
	_reserve_left = maxf(_reserve_left - delta, 0.0)
	_fade(banner, _banner_left, BANNER_SECONDS)
	_fade(dodge, _dodge_left, DODGE_SECONDS)
	_fade(reserve, _reserve_left, RESERVE_SECONDS)


func _announce(key: Variant, text: String, color: Color) -> void:
	if _shown.has(key):
		return
	_shown[key] = true
	_show_banner(text, color)


func _show_banner(text: String, color: Color) -> void:
	banner.text = text
	banner.add_theme_color_override("font_color", color)
	_banner_left = BANNER_SECONDS


## Shown while time is left, popping in larger and fading over its last third.
static func _fade(label: Label, left: float, total: float) -> void:
	label.visible = left > 0.0
	if not label.visible:
		return
	var age := 1.0 - left / total
	label.modulate.a = clampf(left / (total / 3.0), 0.0, 1.0)
	var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - age * 6.0)
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(pop, pop)


func _word(font_size: int) -> Label:
	var label := UiKit.label("", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_constant_override("outline_size", 14)
	label.visible = false
	add_child(label)
	return label


func _place() -> void:
	var view := get_viewport().get_visible_rect().size
	for pair: Array in [[banner, BANNER_AT], [dodge, DODGE_AT]]:
		var label: Label = pair[0]
		label.position = Vector2(0.0, view.y * float(pair[1]))
		label.size = Vector2(view.x, label.size.y)
	reserve.position = Vector2(32.0, view.y * DODGE_AT + 90.0)
