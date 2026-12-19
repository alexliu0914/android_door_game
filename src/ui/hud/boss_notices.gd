class_name BossNotices
extends Control
## Short words over the boss fight (P4-A2, GAME_DESIGN.md 7, 11): 激怒！ below half health, 狂暴！
## below a quarter, 極限狂暴！ at the full enrage, each at most once a run; 完美閃避！ (nothing lost) or
## 部分閃避 (at most half the estimate lost; it was 成功迴避！ until the v0.1.7 phone feedback, where it
## stood over 46 fallen soldiers) after a dodge (BOSS_DODGED). No number: the loss has its own
## "-46" over the army (BossFeedback). The next warning takes the dodge word away, so it is
## never read as belonging to the new attack; 緊急增援！ +90 when the emergency reinforcement comes
## (BOSS_RESCUE, P4-A5). What the reserve is doing has its own HUD line
## (BattleHud.reserve_text), which replaced the "預備 -32" word of P4-A2: with the delayed refill
## it would count up all fight. The words sit in the upper third, between the boss bar and the
## ground warnings, never over the army. A blow that crosses two thresholds comes as one phase
## event (BossSim.damage), so only the higher word shows.
## Presentation only: it reads events and the world's readouts.

const RAGE_WORDS := {1: "激怒！", 2: "狂暴！"}
const FULL_WORD := "極限狂暴！"
const RESCUE_WORD := "緊急增援！ +%d"
const DODGE_WORDS: PackedStringArray = ["完美閃避！", "部分閃避"]
const BANNER_SECONDS := 1.6
const DODGE_SECONDS := 0.9
const BANNER_COLOR := Color(1.0, 0.45, 0.15)
const FULL_COLOR := Color(1.0, 0.15, 0.1)
const RESCUE_COLOR := Color(0.45, 1.0, 0.6)
const DODGE_COLORS: Array[Color] = [Color(1.0, 0.85, 0.25), Color(1.0, 0.74, 0.12)]
## Share of the screen's height the banner and the dodge word stand at.
const BANNER_AT := 0.2
const DODGE_AT := 0.28

var banner: Label
var dodge: Label

var _banner_left: float = 0.0
var _dodge_left: float = 0.0
## Words already shown this run (keys of RAGE_WORDS, and FULL_WORD).
var _shown := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner = _word(96)
	dodge = _word(64)
	get_viewport().size_changed.connect(_place)
	_place()


func reset() -> void:
	_shown.clear()
	_banner_left = 0.0
	_dodge_left = 0.0
	banner.visible = false
	dodge.visible = false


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
			SimEventBuffer.Kind.BOSS_TELEGRAPH, SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH:
				_dodge_left = 0.0
			SimEventBuffer.Kind.BOSS_SMASH_TELEGRAPH:
				_dodge_left = 0.0


func _process(delta: float) -> void:
	_banner_left = maxf(_banner_left - delta, 0.0)
	_dodge_left = maxf(_dodge_left - delta, 0.0)
	_fade(banner, _banner_left, BANNER_SECONDS)
	_fade(dodge, _dodge_left, DODGE_SECONDS)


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
