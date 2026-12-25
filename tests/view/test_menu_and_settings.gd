extends GutTest
## Main menu, settings and the way between menu and battle (P3-5). Looks are for the phone
## acceptance list; here: start opens a battle, the result screen's menu button returns, and each
## setting reaches what it controls, also in the middle of a run.

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _main: MainApp


func before_each() -> void:
	_main = MAIN_SCENE.instantiate() as MainApp
	add_child_autofree(_main)
	await wait_process_frames(2)


func after_each() -> void:
	# Volume and vibration are global; leave them as the next test expects.
	Haptics.enabled = true
	AudioServer.set_bus_mute(0, false)
	AudioServer.set_bus_volume_db(0, 0.0)
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED


func _press(root: Node, text: String) -> void:
	for node in root.find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if b is Button and (b as Button).text == text and b.is_visible_in_tree():
			b.pressed.emit()
			return
	fail_test("no visible button %s" % text)


func _step(button_name: String, times: int) -> void:
	var b := _main.get_node("SettingsPanel").find_child(button_name, true, false) as Button
	for k in times:
		b.pressed.emit()


func _toggle(text: String) -> CheckButton:
	for node in _main.get_node("SettingsPanel").find_children("*", "CheckButton", true, false):
		if (node as CheckButton).text == text:
			return node as CheckButton
	return null


func test_the_project_starts_in_the_main_menu() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main.tscn")
	var menu := _main.get_node("MainMenu") as MainMenu
	assert_true(menu.visible)
	assert_null(_main.battle())
	var version := str(ProjectSettings.get_setting("application/config/version"))
	assert_eq(menu.version_label(), "v" + version)


func test_start_opens_a_battle_and_the_result_menu_button_returns() -> void:
	var menu := _main.get_node("MainMenu") as MainMenu
	_press(menu, "開始")
	await wait_process_frames(3)
	var battle := _main.battle()
	assert_not_null(battle)
	assert_false(menu.visible)
	assert_eq(battle.world().phase, SimWorld.Phase.RUNNING)
	battle.get_node("DebugMenu").spawn_requested.emit(300)
	battle.game_speed = 4.0
	var result := battle.get_node("ResultPanel") as ResultPanel
	await wait_until(func() -> bool: return result.visible, 30.0)
	_press(result, "主選單")
	await wait_process_frames(2)
	assert_null(_main.battle())
	assert_false(is_instance_valid(battle), "the battle scene was freed")
	assert_true(menu.visible)
	_press(menu, "開始")
	await wait_process_frames(2)
	assert_not_null(_main.battle(), "and a new battle can start")


func test_settings_open_from_the_menu_and_close_again() -> void:
	var panel := _main.get_node("SettingsPanel") as SettingsPanel
	assert_false(panel.visible)
	_press(_main.get_node("MainMenu"), "設定")
	assert_true(panel.visible)
	_press(panel, "返回")
	assert_false(panel.visible)


func test_settings_reach_the_battle() -> void:
	_press(_main.get_node("MainMenu"), "設定")
	_step("SensitivityUp", 10)
	_step("VolumeDown", 5)
	_toggle("震動").button_pressed = false
	_toggle("傷害數字").button_pressed = false
	assert_eq(_main.settings.sensitivity, 2.0)
	assert_eq(_main.settings.master_volume, 0.5)
	_press(_main.get_node("SettingsPanel"), "返回")
	_press(_main.get_node("MainMenu"), "開始")
	await wait_process_frames(3)
	var battle := _main.battle()
	var view := battle.get_node("BattleView") as BattleView
	var input := battle.get_node("InputAdapter") as InputAdapter
	assert_almost_eq(input.drag_scale, view.drag_scale() * 2.0, 1e-6)
	assert_false(Haptics.enabled)
	assert_false(Haptics.vibrate(Haptics.BREAK), "switched off: no buzz")
	assert_almost_eq(AudioServer.get_bus_volume_db(0), linear_to_db(0.5), 1e-3)
	assert_false(view.damage_numbers_enabled())


func test_picture_quality_switches_the_soldiers_and_the_smoothing() -> void:
	var panel := _main.get_node("SettingsPanel") as SettingsPanel
	_press(_main.get_node("MainMenu"), "設定")
	_press(panel, "畫質：高畫質")
	assert_eq(_main.settings.quality, GameSettings.Quality.PERFORMANCE)
	_press(panel, "返回")
	_press(_main.get_node("MainMenu"), "開始")
	await wait_process_frames(3)
	var soldiers := _main.battle().get_node("BattleView/Army/Soldiers") as SoldierRenderer
	assert_eq(soldiers.model().resource_path, SoldierModel.LITE)
	assert_eq(_main.get_viewport().msaa_3d, Viewport.MSAA_DISABLED)
	var world := _main.battle().world()
	_main.settings.quality = GameSettings.Quality.HIGH
	assert_eq(soldiers.model().resource_path, SoldierModel.STANDARD, "also in the middle of a run")
	assert_eq(_main.get_viewport().msaa_3d, Viewport.MSAA_2X)
	assert_eq(_main.battle().world(), world, "which goes on")


func test_a_change_during_a_run_applies_at_once() -> void:
	_press(_main.get_node("MainMenu"), "開始")
	await wait_process_frames(3)
	var battle := _main.battle()
	var view := battle.get_node("BattleView") as BattleView
	var input := battle.get_node("InputAdapter") as InputAdapter
	var base := input.drag_scale
	assert_true(view.damage_numbers_enabled())
	assert_true(Haptics.enabled)
	_main.settings.sensitivity = 0.5
	_main.settings.damage_numbers = false
	_main.settings.vibration = false
	_main.settings.master_volume = 0.0
	assert_almost_eq(input.drag_scale, base * 0.5, 1e-6)
	assert_false(view.damage_numbers_enabled())
	assert_false(Haptics.enabled)
	assert_true(AudioServer.is_bus_mute(0), "volume 0 is silence")


func test_settings_clamp_and_report_only_real_changes() -> void:
	var s := GameSettings.new()
	watch_signals(s)
	s.sensitivity = 10.0
	assert_eq(s.sensitivity, GameSettings.SENSITIVITY_MAX)
	s.sensitivity = GameSettings.SENSITIVITY_MAX
	s.master_volume = -1.0
	assert_eq(s.master_volume, 0.0)
	assert_signal_emit_count(s, "changed", 2)


func test_settings_labels() -> void:
	assert_eq(SettingsPanel.sensitivity_text(1.5), "靈敏度 1.5×")
	assert_eq(SettingsPanel.volume_text(0.85), "音量 85%")


func test_plus_and_minus_buttons_step_sensitivity_and_volume() -> void:
	# Phone acceptance: the sliders could not be dragged (with mouse emulation from touch off, a
	# slider never sees the finger). Plain buttons, like Start and Back that work on the phone,
	# step each value instead.
	_press(_main, "設定")
	await wait_process_frames(2)
	var panel := _main.get_node("SettingsPanel") as SettingsPanel
	assert_eq(panel.find_children("*", "HSlider", true, false).size(), 0, "no slider left")
	_main.settings.sensitivity = 1.0
	_main.settings.master_volume = 0.5
	(panel.find_child("SensitivityUp", true, false) as Button).pressed.emit()
	(panel.find_child("VolumeDown", true, false) as Button).pressed.emit()
	assert_almost_eq(_main.settings.sensitivity, 1.1, 1e-5)
	assert_almost_eq(_main.settings.master_volume, 0.4, 1e-5)
	assert_eq(
		(
			panel
			. find_children("*", "Label", true, false)
			. filter(func(l: Label) -> bool: return l.text == "靈敏度 1.1×")
			. size()
		),
		1,
		"the label follows"
	)
	for k in 30:
		(panel.find_child("VolumeDown", true, false) as Button).pressed.emit()
	assert_eq(_main.settings.master_volume, 0.0, "stops at 0")
