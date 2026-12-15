class_name BattleHud
extends CanvasLayer
## In-battle HUD: soldier count with reserve, power, bonuses, kills, and the stress switch.
## The switch exists in release builds too, because performance is measured on release builds
## (DECISIONS.md D16, D17) where the debug menu is absent.

signal stress_toggled

var _world: SimWorld
var _monitor: PerfMonitor
var _status: Label
var _power: Label
var _bonus: Label
var _stress_button: Button
var _perf: PerfPanel
var _margin: MarginContainer


func _ready() -> void:
	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 32)
	add_child(_margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(column)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	_status = UiKit.label("", 40)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_status)
	_stress_button = UiKit.button("壓力測試", 32)
	_stress_button.pressed.connect(func() -> void: stress_toggled.emit())
	top.add_child(_stress_button)
	_power = UiKit.label("", 40)
	column.add_child(_power)
	_bonus = UiKit.label("", 34)
	_bonus.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	column.add_child(_bonus)
	_perf = PerfPanel.new()
	_perf.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(_perf)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func bind(world: SimWorld, monitor: PerfMonitor) -> void:
	_world = world
	_monitor = monitor
	var stress := world.mode == RunConfig.Mode.STRESS
	_stress_button.text = "結束壓測" if stress else "壓力測試"
	_perf.visible = stress
	_perf.bind(monitor, world)
	refresh()


func refresh() -> void:
	if _world == null:
		return
	_status.text = status_text(_world.soldier_count, _world.reserve_count, _world.kills)
	_power.text = power_text(_world.power)
	_bonus.text = bonus_text(_world.atk_bonus, _world.spd_bonus, _world.range_bonus)
	_bonus.visible = not _bonus.text.is_empty()
	if _perf.visible:
		_perf.refresh()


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


func _apply_safe_area() -> void:
	# Below the version/FPS line of DebugOverlay.
	_margin.add_theme_constant_override("margin_top", UiKit.safe_top(get_viewport()) + 96)
