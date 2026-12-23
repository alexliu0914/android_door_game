extends GutTest
## Where the panels of the R5 prototype lie (P4-A6.0-R5-3), on the owner's phone and on a shorter
## screen: within one thumb's reach, off the soldiers, and off the road where gates and the boss
## come from.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Menu := preload("res://prototypes/infantry/r5/r5_menu.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
## Android's 48 dp on that phone, and the strip at the bottom its swipe home needs (16 dp).
const TOUCH := 112.0
const SWIPE_HOME := 48.0
const PHONE := Vector2i(1080, 2316)

var _window: SubViewport
var _preview: Preview
var _stage: Stage


func before_each() -> void:
	Models.folder = "res://no_such_folder/"
	_window = SubViewport.new()
	_window.size = PHONE
	add_child_autofree(_window)
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	_preview.manual = true
	_window.add_child(_preview)
	Models.folder = Models.FOLDER
	_stage = _preview.stage()
	await wait_process_frames(2)


func _button(text: String) -> Rect2:
	for found in _preview.find_children("*", "Button", true, false):
		if (found as Button).text == text:
			return (found as Button).get_global_rect()
	fail_test("no button %s" % text)
	return Rect2()


## Everybody drawn from head to heels, on the screen.
func _soldiers() -> Array[Rect2]:
	var frame := _stage.army.frame
	var eye := _stage.camera
	var out: Array[Rect2] = []
	for i in frame.figure_count:
		var feet := Vector3(frame.x[i], 0.0, frame.z[i])
		var man := Rect2(eye.unproject_position(feet), Vector2.ZERO)
		for part: Vector3 in [Vector3(0, 0.85, 0), Vector3(-0.2, 0.4, 0), Vector3(0.2, 0.4, 0.15)]:
			man = man.expand(eye.unproject_position(feet + part))
		out.append(man)
	return out


func test_the_bar_lies_low_and_leaves_the_swipe_home_alone() -> void:
	for text: String in ["選單", "數據", "重新開始", "隱藏全部"]:
		var at := _button(text)
		assert_gte(at.size.y, TOUCH, text)
		assert_gte(at.size.x, TOUCH, text)
		assert_gt(at.position.y, PHONE.y * 0.9, "%s is at the bottom" % text)
		assert_lte(at.end.y, PHONE.y - SWIPE_HOME, "%s ends above the swipe" % text)


func test_the_open_menu_covers_no_soldier() -> void:
	_preview.open_menu(true)
	for mode: Rules.Mode in [Rules.Mode.BASELINE, Rules.Mode.C2, Rules.Mode.C4]:
		_stage.set_mode(mode)
		for n: int in [10, 30, 100, 300]:
			_stage.restart(n)
			_stage.step(1.0 / 60.0)
			var army := _soldiers()
			var top: float = army.map(func(man: Rect2) -> float: return man.position.y).min()
			for tab in Menu.TABS.size():
				_preview.menu().open_tab(tab)
				await wait_process_frames(2)
				var panel := _preview.menu().get_global_rect()
				var what := "tab %d over %d men in mode %d" % [tab, n, mode]
				assert_lt(panel.end.y, top, what)
				assert_gt(panel.position.y, PHONE.y * 0.25, "%s: compact" % what)
			# Between the two pairs of buttons, not under them.
			for text: String in ["數據", "重新開始"]:
				var button := _button(text)
				for man in army:
					assert_false(button.intersects(man), "%s over one of %d" % [text, n])


func test_the_tabs_stay_in_place_under_the_thumb() -> void:
	_preview.open_menu(true)
	var places := {}
	for tab in Menu.TABS.size():
		_preview.menu().open_tab(tab)
		await wait_process_frames(2)
		var at := _button(Menu.TABS[0])
		places[at.position.y] = true
		assert_gte(at.size.y, TOUCH)
		assert_between(at.get_center().y, PHONE.y * 0.5, PHONE.y * 0.62)
	assert_eq(places.size(), 1)


func test_the_numbers_stay_off_the_road() -> void:
	for overlay: bool in [false, true]:
		_stage.overlay.visible = overlay
		for mode: Rules.Mode in [Rules.Mode.BASELINE, Rules.Mode.C2, Rules.Mode.C4]:
			_stage.set_mode(mode)
			_stage.restart(100)
			_stage.step(1.0 / 60.0)
			_preview.hud().write()
			await wait_process_frames(2)
			var box := _preview.hud().get_global_rect()
			for top: Vector3 in [_stage.plan.gate_top(), _stage.plan.boss_top()]:
				var at := _stage.camera.unproject_position(top)
				assert_lt(box.end.y, at.y, "mode %d, overlay %s" % [mode, overlay])


func test_what_comes_down_the_road_closes_the_menu() -> void:
	for text: String in ["Boss 衝撞", "Boss 跳砸", "數字門", "忙碌場面：關"]:
		_preview.open_menu(true)
		_press(text)
		assert_false(_preview.menu().visible, text)
	_preview.open_menu(true)
	_press("壓左牆")
	assert_true(_preview.menu().visible, "the army is in sight anyway")


func _press(text: String) -> void:
	for found in _preview.menu().find_children("*", "Button", true, false):
		if (found as Button).text == text:
			(found as Button).pressed.emit()
			return
	fail_test("no button %s" % text)


func test_the_panels_never_cross_on_a_short_screen() -> void:
	_window.size = Vector2i(1080, 1920)
	_preview.open_menu(true)
	for tab in Menu.TABS.size():
		_preview.menu().open_tab(tab)
		_preview.hud().write()
		await wait_process_frames(2)
		var panel := _preview.menu().get_global_rect()
		assert_false(panel.intersects(_preview.hud().get_global_rect()), "tab %d" % tab)
		assert_lt(panel.end.y, _button("選單").position.y)


func test_no_full_width_mark_follows_a_latin_letter() -> void:
	assert_eq(Kit.plain("R5 Lite C2（畫 150）"), "R5 Lite C2 (畫 150)")
	assert_eq(Kit.plain("最低 FPS＝最差、P95。關（同遊戲）"), "最低 FPS = 最差、P95. 關（同遊戲）")
