extends CanvasLayer
## The panel of the diagnostic app: what is drawn now, and the buttons that change it.

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Soldiers := preload("res://prototypes/diag/diag_soldiers.gd")
const COUNTS: Array[int] = [1, 30, 150, 300]
const TOP := 560.0
const SIDE := 24.0

## diag_app.gd
var _app: Node
var _info: Label
var _box: PanelContainer
var _rows: VBoxContainer
## [button, what says whether it is the chosen one]
var _lit: Array = []


func setup(app: Node) -> void:
	_app = app
	layer = 40
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Kit.theme()
	add_child(root)
	_info = Kit.label("", 24)
	_info.add_theme_constant_override("outline_size", 8)
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_info.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.offset_right = -SIDE
	_info.offset_top = 400.0
	root.add_child(_info)
	_box = PanelContainer.new()
	_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_box.offset_left = SIDE
	_box.offset_right = -SIDE
	_box.offset_top = TOP + 220.0
	_box.visible = false
	root.add_child(_box)
	_rows = VBoxContainer.new()
	_box.add_child(_rows)
	_build()
	var open := Kit.button("診斷選單")
	open.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	open.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	open.offset_left = -SIDE - 220.0
	open.offset_right = -SIDE
	open.offset_top = TOP + 95.0
	open.pressed.connect(func() -> void: _box.visible = not _box.visible)
	root.add_child(open)


func refresh() -> void:
	if not visible:
		return
	_info.text = Kit.plain("\n".join(_now()))
	for pair: Array in _lit:
		(pair[0] as Button).set_pressed_no_signal((pair[1] as Callable).call())


## The phone, as far as an app without permissions can tell.
func device_lines() -> PackedStringArray:
	return [
		"%s, %s" % [OS.get_model_name(), RenderingServer.get_video_adapter_name()],
		RenderingServer.get_video_adapter_api_version(),
		"Android %s, %.0f Hz" % [OS.get_version(), DisplayServer.screen_get_refresh_rate()],
	]


func _now() -> PackedStringArray:
	var soldiers: Soldiers = _app.soldiers
	var model := soldiers.model()
	var army: ArmyView = _app.army
	var clip := army.renderer.clip()
	var frame := army.phase_of(0) * model.clip_frames[clip]
	if soldiers.mode in [Soldiers.Mode.ONE_FRAME, Soldiers.Mode.STATIC]:
		frame = 0.0
	var size := model.bones.get_size()
	var out: PackedStringArray = [
		"模式 %s, %d FPS" % [soldiers.title(), Engine.get_frames_per_second()],
		(
			"%s %d 面, MSAA %s, 畫出 %d 人"
			% [
				"Lite" if soldiers.lite else "Standard",
				model.triangles,
				"2×" if _app.has_msaa() else "關",
				army.mapper.frame.count,
			]
		),
		(
			"VAT %d×%d RGBA32F, %s 第 %.1f 格"
			% [size.x, size.y, SoldierModel.Clip.find_key(clip), frame]
		),
		RenderingServer.get_video_adapter_name(),
	]
	out.append_array(soldiers.shaders.problems)
	return out


func _build() -> void:
	var soldiers: Soldiers = _app.soldiers
	var grid := GridContainer.new()
	grid.columns = 3
	_rows.add_child(grid)
	for mode: Soldiers.Mode in Soldiers.Mode.values():
		_switch(
			grid,
			"%s %s" % [Soldiers.LETTERS[mode], Soldiers.TITLES[mode]],
			func() -> void: soldiers.choose(mode),
			func() -> bool: return soldiers.mode == mode
		)
	var look := _row()
	for lite: bool in [false, true]:
		_switch(
			look,
			"Lite" if lite else "Standard",
			func() -> void: soldiers.set_lite(lite),
			func() -> bool: return soldiers.lite == lite
		)
	for msaa: bool in [false, true]:
		_switch(
			look,
			"MSAA 2×" if msaa else "MSAA 關",
			func() -> void: _app.set_msaa(msaa),
			func() -> bool: return _app.has_msaa() == msaa
		)
	var men := _row()
	for count in COUNTS:
		_push(men, "%d 人" % count, func() -> void: _app.set_army(count))
	_push(men, "跳到 Boss", func() -> void: _app.go_to_boss())
	_build_run()
	var sheets := _row()
	_push(sheets, "一鍵比對所有模式", func() -> void: _app.compare_modes())
	_push(sheets, "一鍵比對畫質設定", func() -> void: _app.compare_settings())
	var more := _row()
	_push(more, "再看上次的比對表", func() -> void: _app.show_last_sheet())
	_push(more, "開啟原版 R5-3 場景", func() -> void: _app.open_original())


func _build_run() -> void:
	var run := _row()
	for stress: bool in [false, true]:
		_switch(
			run,
			"壓力測試" if stress else "正常遊戲",
			func() -> void: _app.set_stress(stress),
			func() -> bool: return _app.is_stress() == stress
		)
	_switch(
		run,
		"暫停畫面",
		func() -> void: _app.set_frozen(not _app.is_frozen()),
		func() -> bool: return _app.is_frozen()
	)
	_switch(
		run,
		"不會陣亡",
		func() -> void: _app.battle.invincible = not _app.battle.invincible,
		func() -> bool: return _app.battle.invincible
	)


func _row() -> HBoxContainer:
	var out := HBoxContainer.new()
	_rows.add_child(out)
	return out


func _push(row: Control, text: String, action: Callable) -> void:
	var button := Kit.button(text)
	button.pressed.connect(action)
	row.add_child(button)


func _switch(row: Control, text: String, action: Callable, chosen: Callable) -> void:
	var button := Kit.button(text, true)
	button.pressed.connect(action)
	row.add_child(button)
	_lit.append([button, chosen])
