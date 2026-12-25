class_name BattleHud
extends CanvasLayer
## In-battle HUD (GAME_DESIGN.md 11): the level's progress bar, or the boss's health bar during
## the boss fight, soldier count with reserve, power, bonuses, crate boosts, combo, kills, the
## boss fight's notices (BossNotices, P4-A2), the boss fight's reserve line (P4-A5: waiting or
## refilling, and whether the emergency reinforcement is still to come), and the stress switch.
## The switch exists in release builds too, because performance is measured on release builds
## (DECISIONS.md D16, D17) where the debug menu is absent.

signal stress_toggled

## The version and FPS line of DebugOverlay stands above the HUD.
const BELOW_OVERLAY := 96
const LINE_GAP := 4
const RESERVE_CALM := Color(0.75, 0.95, 0.8)
const RESERVE_DANGER := Color(1.0, 0.5, 0.4)

var _world: SimWorld
var _monitor: PerfMonitor
var _status: Label
var _reserve: Label
var _power: Label
var _bonus: Label
var _stress_button: Button
var _progress: ProgressBar
var _boss_bar: BossBar
var _buffs: Label
var _combo: Label
var _perf: PerfPanel
var _margin: MarginContainer
var _notices: BossNotices


func _ready() -> void:
	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 32)
	add_child(_margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", LINE_GAP)
	_margin.add_child(column)
	_progress = _make_progress()
	column.add_child(_progress)
	_boss_bar = BossBar.new()
	_boss_bar.visible = false
	column.add_child(_boss_bar)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	_status = UiKit.label("", 40)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_status)
	_stress_button = UiKit.button("壓力測試", 32)
	_stress_button.pressed.connect(func() -> void: stress_toggled.emit())
	top.add_child(_stress_button)
	_reserve = UiKit.label("", 34)
	_reserve.visible = false
	column.add_child(_reserve)
	_power = UiKit.label("", 40)
	column.add_child(_power)
	_bonus = UiKit.label("", 34)
	_bonus.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	column.add_child(_bonus)
	_buffs = UiKit.label("", 34)
	_buffs.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	column.add_child(_buffs)
	_combo = UiKit.label("", 56)
	_combo.add_theme_color_override("font_color", Color(1.0, 0.75, 0.25))
	column.add_child(_combo)
	_perf = PerfPanel.new()
	_perf.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(_perf)
	_notices = BossNotices.new()
	add_child(_notices)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func bind(world: SimWorld, monitor: PerfMonitor) -> void:
	_world = world
	_monitor = monitor
	var stress := world.mode == RunConfig.Mode.STRESS
	_stress_button.text = "結束壓測" if stress else "壓力測試"
	_perf.visible = stress
	_perf.bind(monitor, world)
	_notices.reset()
	refresh()


func refresh() -> void:
	if _world == null:
		return
	_status.text = status_text(_world.soldier_count, _world.reserve_count, _world.kills)
	_power.text = power_text(_world.power)
	_bonus.text = bonus_text(_world.atk_bonus, _world.spd_bonus, _world.range_bonus)
	_bonus.visible = not _bonus.text.is_empty()
	var w := _world
	_buffs.text = buff_text(w.buff_spd, w.buff_spd_left, w.buff_atk, w.buff_atk_left)
	_buffs.visible = not _buffs.text.is_empty()
	_combo.text = combo_text(w.combo)
	_combo.visible = not _combo.text.is_empty()
	_refresh_bars()
	_refresh_reserve()
	if _perf.visible:
		_perf.refresh()


## The frame's sim events, for the boss fight's notices.
func consume_events(events: SimEventBuffer) -> void:
	_notices.consume_events(events)


func notices() -> BossNotices:
	return _notices


## Soldiers on the field, with the reserve waiting off the field in brackets: "300 (+120)".
static func count_text(field: int, reserve: int) -> String:
	return "%d (+%d)" % [field, reserve] if reserve > 0 else str(field)


static func status_text(field: int, reserve: int, kills: int) -> String:
	return "士兵 %s   擊殺 %d" % [count_text(field, reserve), kills]


static func power_text(power: float) -> String:
	return "戰力 %d" % roundi(power)


## Only the bonuses the army holds; empty when it holds none.
static func bonus_text(atk: float, spd: float, range_bonus: float) -> String:
	var parts: PackedStringArray = []
	for entry: Array in [["ATK", atk], ["SPD", spd], ["RANGE", range_bonus]]:
		var v: float = entry[1]
		if v > 0.0:
			parts.append("%s +%s" % [entry[0], TextFormat.percent(v)])
	return "  ".join(parts)


## Active crate boosts with their seconds left: "射速 +50% 4s"; empty when none is active.
static func buff_text(spd: float, spd_left: float, atk: float, atk_left: float) -> String:
	var parts: PackedStringArray = []
	for entry: Array in [["射速", spd, spd_left], ["攻擊", atk, atk_left]]:
		var v: float = entry[1]
		var left: float = entry[2]
		if v > 0.0 and left > 0.0:
			parts.append("%s +%s %ds" % [entry[0], TextFormat.percent(v), ceili(left)])
	return "  ".join(parts)


## "Combo 7" from the second kill in a row on; empty otherwise (GAME_DESIGN.md 10).
static func combo_text(combo: int) -> String:
	return "Combo %d" % combo if combo >= 2 else ""


## What the reserve is doing in the boss fight (BossRefill, P4-A5), in two short lines: the wait
## or the refill, then the emergency reinforcement. `wait_left` in seconds, `rate` in soldiers a
## second. `stopped` (D33): no wait, rate or "standing by" any more, they would promise soldiers
## that are not coming.
static func reserve_text(
	reserve: int, wait_left: float, refilling: bool, rate: float, rescue_used: bool, stopped: bool
) -> String:
	var refill := "預備隊待命"
	if reserve <= 0:
		refill = "預備隊 0"
	elif stopped:
		refill = "正常補兵已停止"
	elif wait_left > 0.0:
		# Rounded up, so the last steps of the wait never read as 0.0.
		refill = "補兵等待 %s 秒" % String.num(ceilf(wait_left * 10.0 - 1e-4) / 10.0, 1)
	elif refilling:
		refill = "補兵中 +%d／秒" % roundi(rate)
	return refill + "\n" + rescue_text(reserve, rescue_used)


## The emergency reinforcement's line: still to come, spent, or impossible without a reserve.
static func rescue_text(reserve: int, rescue_used: bool) -> String:
	if rescue_used:
		return "緊急增援已用盡：再次全滅即戰敗"
	return "緊急增援：可用" if reserve > 0 else "無預備隊：全滅即戰敗"


## Whether the next emptied field loses the run: the reinforcement is spent or has nobody to send.
static func last_stand(reserve: int, rescue_used: bool) -> bool:
	return rescue_used or reserve <= 0


func reserve_line() -> Label:
	return _reserve


## The reserve line shows only while the boss is on the field.
func _refresh_reserve() -> void:
	var boss := _world.boss
	_reserve.visible = _world.mode == RunConfig.Mode.BATTLE and boss.active
	if not _reserve.visible:
		return
	var reserve := _world.reserve_count
	_reserve.text = reserve_text(
		reserve,
		boss.refill_wait_left,
		boss.refilling,
		boss.refill_rate,
		boss.rescue_used,
		boss.refill_stopped
	)
	var danger := last_stand(reserve, boss.rescue_used)
	_reserve.add_theme_color_override("font_color", RESERVE_DANGER if danger else RESERVE_CALM)


## The boss fight swaps the level's progress bar for the boss's health bar. The stress scenario
## runs no level, so it shows neither.
func _refresh_bars() -> void:
	var boss := _world.boss
	var battle := _world.mode == RunConfig.Mode.BATTLE
	var fighting := battle and boss.active
	_boss_bar.visible = fighting
	_progress.visible = battle and not fighting and not _world.level.boss_started
	if fighting:
		_boss_bar.show_boss(
			boss.display_name,
			boss.hp / boss.max_hp,
			boss.phase_thresholds,
			boss.phase,
			boss.enrage_level,
			boss.fully_enraged
		)
	elif _progress.visible:
		_progress.value = _world.level.progress


func _make_progress() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 24.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.35, 0.75, 1.0)
	bar.add_theme_stylebox_override("fill", fill)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.05, 0.07, 0.1, 0.7)
	bar.add_theme_stylebox_override("background", back)
	return bar


## Pixels below the safe area that the HUD takes while the army runs, with every line showing that
## stays for longer than a moment: what the camera must keep gate rows clear of. The same whatever
## is shown right now, so the camera's framing never depends on the state of a run.
func covered_height() -> float:
	var out := float(BELOW_OVERLAY)
	var lines: Array[Control] = [_progress, _stress_button, _power, _bonus]
	for line in lines:
		out += line.get_combined_minimum_size().y + LINE_GAP
	return out - LINE_GAP


func _apply_safe_area() -> void:
	_margin.add_theme_constant_override(
		"margin_top", UiKit.safe_top(get_viewport()) + BELOW_OVERLAY
	)
