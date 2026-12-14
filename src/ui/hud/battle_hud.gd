class_name BattleHud
extends CanvasLayer
## In-battle HUD: soldier and kill counts, and the stress-test switch. The switch exists in
## release builds too, because performance is measured on release builds (DECISIONS.md D16,
## D17) where the debug menu is absent.

signal stress_toggled

var _world: SimWorld
var _monitor: PerfMonitor
var _status: Label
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
	_status.text = status_text(_world.soldier_count, _world.kills)
	if _perf.visible:
		_perf.refresh()


static func status_text(soldiers: int, kills: int) -> String:
	return "士兵 %d   擊殺 %d" % [soldiers, kills]


func _apply_safe_area() -> void:
	# Below the version/FPS line of DebugOverlay.
	_margin.add_theme_constant_override("margin_top", UiKit.safe_top(get_viewport()) + 96)
