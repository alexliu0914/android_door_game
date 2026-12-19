class_name DebugMenu
extends CanvasLayer
## Debug Menu v0 (P1-7). Debug builds only: a three-finger tap (F3 on desktop) opens it.
## Shows the perf readout and sends commands through signals; BattleApp turns them into
## SimInput, so the sim only ever sees inputs.

signal speed_selected(speed: float)
signal invincible_toggled(enabled: bool)
signal spawn_requested(count: int)
signal gate_row_requested
signal boss_requested
## P4-A: a BossAttack.Force for the boss's attacks, and whether it stays put between attacks.
signal boss_attack_selected(force: int)
signal boss_hold_toggled(enabled: bool)
## P4-A2: drop the boss to a health phase (1 激怒, 2 狂暴), or move its clock to the time pressure
## (0) or the full enrage (1).
signal boss_phase_requested(phase: int)
signal boss_time_requested(full: bool)
## P4-A3: the boss-fight aim limit in degrees, -1 for battle.json's.
signal boss_aim_selected(deg: float)
## P4-A5: the army becomes exactly this many on the field and in the reserve.
signal army_requested(field: int, reserve: int)
signal stress_toggled

const SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]
const SPAWN_AMOUNTS: Array[int] = [10, 50, 200]
const OPEN_FINGERS := 3
## Button text per BossAttack.Force.
const BOSS_ATTACKS: PackedStringArray = ["Boss：自動", "只衝撞", "只跳躍", "只重拳"]
## Phase buttons (index + 1 is the phase) and time buttons.
const BOSS_PHASES: PackedStringArray = ["→ 激怒", "→ 狂暴"]
const BOSS_TIMES: PackedStringArray = ["→ 時間壓力", "→ 極限狂暴"]
## Aim limit buttons (P4-A3): -1 is battle.json's value.
const BOSS_AIMS: Array[float] = [-1.0, 0.0, 15.0, 20.0, 30.0]

## Boss-fight armies (P4-A5), [field, reserve]: watch the delayed refill; an emptied field with a
## reserve of 90 or more, of less than 90, and with none.
const ARMIES: Array[Vector2i] = [
	Vector2i(300, 300), Vector2i(300, 40), Vector2i(300, 0), Vector2i(30, 300)
]

var _touches := {}
var _panel: PanelContainer
var _perf: PerfPanel
var _speed_label: Label
var _aim_label: Label
var _aim_deg: float = -1.0
var _world: SimWorld


func _ready() -> void:
	layer = 20
	if not OS.is_debug_build():
		queue_free()
		return
	_build()
	_panel.visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_touches[touch.index] = true
			if _touches.size() == OPEN_FINGERS:
				toggle()
		else:
			_touches.erase(touch.index)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.physical_keycode == KEY_F3:
			toggle()


func toggle() -> void:
	_panel.visible = not _panel.visible


func is_open() -> bool:
	return _panel != null and _panel.visible


func bind(monitor: PerfMonitor, world: SimWorld) -> void:
	_world = world
	if _perf != null:
		_perf.bind(monitor, world)
		_show_aim()


func refresh(speed: float) -> void:
	if is_open():
		_perf.refresh()
		_speed_label.text = "遊戲速度 %s×" % speed


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_panel.offset_left = 32
	_panel.offset_right = -32
	_panel.offset_top = 340
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.92)
	style.set_content_margin_all(24)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	_panel.add_child(box)
	box.add_child(UiKit.label("Debug Menu（三指點擊關閉）", 36))
	_perf = PerfPanel.new()
	box.add_child(_perf)
	_speed_label = UiKit.label("", 32)
	box.add_child(_speed_label)
	box.add_child(_row(SPEEDS.map(func(s: float) -> Button: return _speed_button(s))))
	var invincible := CheckButton.new()
	invincible.text = "無敵"
	invincible.add_theme_font_size_override("font_size", 36)
	invincible.focus_mode = Control.FOCUS_NONE
	invincible.toggled.connect(func(on: bool) -> void: invincible_toggled.emit(on))
	box.add_child(invincible)
	box.add_child(_row(SPAWN_AMOUNTS.map(func(n: int) -> Button: return _spawn_button(n))))
	var gate_row := UiKit.button("生成門排", 32)
	gate_row.pressed.connect(func() -> void: gate_row_requested.emit())
	box.add_child(gate_row)
	var boss := UiKit.button("跳到 Boss", 32)
	boss.pressed.connect(func() -> void: boss_requested.emit())
	box.add_child(boss)
	_add_boss_rows(box)
	_aim_label = UiKit.label("", 28)
	box.add_child(_aim_label)
	box.add_child(_row(BOSS_AIMS.map(_boss_aim_button)))
	var hold := CheckButton.new()
	# Under the hold a forced smash waits for the boss to come close, which it never does.
	hold.text = "Boss 攻擊之間不移動（只重拳時不出招）"
	hold.add_theme_font_size_override("font_size", 32)
	hold.focus_mode = Control.FOCUS_NONE
	hold.toggled.connect(func(on: bool) -> void: boss_hold_toggled.emit(on))
	box.add_child(hold)
	var stress := UiKit.button("切換壓力測試場景", 32)
	stress.pressed.connect(func() -> void: stress_toggled.emit())
	box.add_child(stress)


## The boss's attacks, phases and clock, and the armies to meet it with (P4-A5).
func _add_boss_rows(box: VBoxContainer) -> void:
	box.add_child(_row(range(BOSS_ATTACKS.size()).map(_boss_attack_button)))
	box.add_child(_row(range(BOSS_PHASES.size()).map(_boss_phase_button)))
	box.add_child(_row(range(BOSS_TIMES.size()).map(_boss_time_button)))
	box.add_child(UiKit.label("軍團：場上＋預備（歸零測試再按「→ 極限狂暴」）", 28))
	box.add_child(_row(ARMIES.map(_army_button)))


func _row(buttons: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	for b: Button in buttons:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	return row


func _speed_button(speed: float) -> Button:
	var b := UiKit.button("%s×" % speed, 32)
	b.pressed.connect(func() -> void: speed_selected.emit(speed))
	return b


func _spawn_button(count: int) -> Button:
	var b := UiKit.button("+%d 敵" % count, 32)
	b.pressed.connect(func() -> void: spawn_requested.emit(count))
	return b


func _boss_attack_button(force: int) -> Button:
	var b := UiKit.button(BOSS_ATTACKS[force], 28)
	b.pressed.connect(func() -> void: boss_attack_selected.emit(force))
	return b


func _army_button(army: Vector2i) -> Button:
	var b := UiKit.button("%d＋%d" % [army.x, army.y], 28)
	b.pressed.connect(func() -> void: army_requested.emit(army.x, army.y))
	return b


func _boss_phase_button(k: int) -> Button:
	var b := UiKit.button(BOSS_PHASES[k], 28)
	b.pressed.connect(func() -> void: boss_phase_requested.emit(k + 1))
	return b


func _boss_aim_button(deg: float) -> Button:
	var b := UiKit.button("正式" if deg < 0.0 else ("關閉 0°" if deg == 0.0 else "%d°" % deg), 28)
	b.pressed.connect(
		func() -> void:
			_aim_deg = deg
			_show_aim()
			boss_aim_selected.emit(deg)
	)
	return b


func _show_aim() -> void:
	if _aim_label == null:
		return
	var data := "?" if _world == null else "%d°" % _world.boss_aim_data_deg
	var now := "正式設定 %s" % data if _aim_deg < 0.0 else "%d°" % _aim_deg
	_aim_label.text = "Boss 瞄準角度：%s" % now


func _boss_time_button(k: int) -> Button:
	var b := UiKit.button(BOSS_TIMES[k], 28)
	b.pressed.connect(func() -> void: boss_time_requested.emit(k == 1))
	return b
