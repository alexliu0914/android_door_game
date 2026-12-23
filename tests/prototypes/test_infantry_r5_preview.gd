extends GutTest
## The R5 phone prototype (P4-A6.0-R5-3): the menu's buttons reach the stage, everything can be
## switched at any moment, scenarios replay alike, and a missing model is only a message. The
## models are stand-ins built in code, so this passes with and without the real files.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Args := preload("res://prototypes/infantry/r5/r5_capture_args.gd")
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const Menu := preload("res://prototypes/infantry/r5/r5_menu.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")
const STEP := 1.0 / 60.0

var _bank: Bank
var _preview: Preview
var _stage: Stage


func before_all() -> void:
	Models.folder = "res://no_such_folder/"
	var scene := Fixture.scene()
	_bank = Bank.new()
	_bank.build(scene)
	scene.free()


func after_all() -> void:
	Models.folder = Models.FOLDER


func before_each() -> void:
	_open(true)


func _open(with_models: bool) -> void:
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	_preview.manual = true
	add_child_autofree(_preview)
	_stage = _preview.stage()
	if with_models:
		for model: Models.Model in [Models.Model.LITE, Models.Model.STANDARD]:
			_stage.models.adopt(model, _bank)
		_stage.set_model(Models.Model.STANDARD)


func _play(frames: int) -> void:
	for i in frames:
		_stage.step(STEP)


func _button(text: String) -> Button:
	for found in _preview.menu().find_children("*", "Button", true, false):
		if (found as Button).text.begins_with(text):
			return found
	fail_test("no button %s" % text)
	return Button.new()


func _press(text: String) -> void:
	_button(text).pressed.emit()


func test_buttons_reach_the_stage() -> void:
	_press("R2 Standard")
	assert_eq(_stage.model, Models.Model.R2)
	assert_true(_stage.troops.r2().visible)
	assert_false(_stage.troops.r5().visible)
	_press("R5 Lite")
	assert_eq(_stage.model, Models.Model.LITE)
	assert_true(_stage.troops.r5().visible)
	_press("Baseline")
	assert_eq(_stage.army.mode(), Rules.Mode.BASELINE)
	assert_eq(_stage.plan.mode, Rules.Mode.BASELINE)
	_press("C2")
	assert_eq(_stage.army.mode(), Rules.Mode.C2)
	_press("正式跑道")
	assert_eq(_stage.env, Stage.Env.LANE)
	assert_true(_stage.lane.visible)
	_press("Defeat")
	assert_eq(_stage.anim, Troops.Anim.DEFEAT)
	_press("36 度")
	assert_eq(_stage.plan.pitch, 36.0)
	_press("+30%")
	assert_eq(_stage.plan.factor, 1.30)
	_press("×1.15")
	assert_eq(_stage.plan.spread_at_30, 1.15)
	_press("×1.7")
	assert_eq(_stage.troops.step_rate, 1.7)
	_press("同步齊射")
	assert_true(_stage.volleys)
	_press("512")
	assert_true(_stage.half_textures)


func test_switches_turn_and_say_so() -> void:
	var reads := {
		"接觸陰影": func() -> bool: return _stage.troops.shadow,
		"射擊": func() -> bool: return _stage.bullets_on,
		"預警": func() -> bool: return _stage.acts.warnings_on,
		"碰撞顯示": func() -> bool: return _stage.overlay.visible,
		"法線貼圖": func() -> bool: return _stage.normal_map,
		"動畫：": func() -> bool: return _stage.animated,
		"影格內插": func() -> bool: return _stage.between_frames,
	}
	for title: String in reads:
		var before: bool = (reads[title] as Callable).call()
		var button := _button(title)
		button.pressed.emit()
		assert_eq((reads[title] as Callable).call(), not before, title)
		assert_eq(button.button_pressed, not before, "%s is lit when on" % title)
		assert_string_ends_with(button.text, "關" if before else "開")


func test_choices_stay_lit_across_tabs() -> void:
	_press("R5 Lite")
	for tab in Menu.TABS.size():
		_preview.menu().open_tab(tab)
		assert_eq(_preview.menu().current_tab(), tab)
	_preview.menu().open_tab(0)
	assert_true(_button("R5 Lite").button_pressed)
	assert_false(_button("R5 Standard").button_pressed)


## The wrapped notes and the page's height depend on each other. Once that went round for ever
## inside a frame, when a page was a little too high for its place, and took the app down.
func test_pages_settle_at_any_height() -> void:
	var menu := _preview.menu()
	_preview.open_menu(true)
	var edge := get_viewport().get_visible_rect().size.y * Preview.MENU_BOTTOM
	var changes := [0]
	for page in menu._pages:
		page.minimum_size_changed.connect(func() -> void: changes[0] += 1)
	for most in range(200, 800, 40):
		menu.fit(most)
		for tab in Menu.TABS.size():
			menu.open_tab(tab)
			await wait_process_frames(1)
			assert_gt(menu._pages[tab].size.x, 900.0, "tab %d keeps its width at %d" % [tab, most])
			var lower := menu.get_global_rect().end.y
			assert_almost_eq(lower, edge, 1.0, "tab %d opens upwards at %d" % [tab, most])
	assert_lt(changes[0], 200)


func test_buttons_are_big_enough_for_a_thumb() -> void:
	for found in _preview.find_children("*", "Button", true, false):
		assert_gte((found as Button).custom_minimum_size.y, 112.0, (found as Button).text)


func test_missing_models_leave_r2_and_a_message() -> void:
	_open(false)
	assert_eq(_stage.model, Models.Model.R2)
	assert_false(_stage.set_model(Models.Model.LITE))
	assert_eq(_stage.model, Models.Model.R2)
	assert_string_contains(_stage.models.problem(Models.Model.LITE), "infantry_r5_lite.glb")
	assert_true(_button("R5 Lite (缺檔)").disabled)
	_play(5)
	assert_eq(_stage.troops.r2().multimesh.visible_instance_count, 61, "100 in C2")
	assert_true(_preview.hud().lines({"frames": 0}).size() > 5)


func test_the_first_picture() -> void:
	assert_eq(_stage.models.first_choice(), Models.Model.LITE)
	assert_eq([_stage.army.real_count(), _stage.army.mode()], [100, Rules.Mode.C4])
	assert_eq([_stage.plan.mode, _stage.plan.pitch], [Rules.Mode.C4, 38.0])
	assert_eq([_stage.plan.factor, _stage.plan.spread_at_30], [1.20, 1.10])
	assert_eq([_stage.env, _stage.anim], [Stage.Env.ISLAND, Troops.Anim.RUN_SHOOT])
	assert_eq(_stage.view, Stage.View.GAME)
	assert_eq([_stage.volleys, _stage.half_textures], [false, false])
	assert_eq(get_viewport().msaa_3d, Viewport.MSAA_DISABLED, "as the game")
	assert_string_contains("".join(_preview.hud().lines({"frames": 0})), "反鋸齒 關")
	_press("MSAA 2×")
	assert_eq(get_viewport().msaa_3d, Viewport.MSAA_2X, "one tap away")
	assert_string_contains("".join(_preview.hud().lines({"frames": 0})), "反鋸齒 2×")


## Pitch, size and spacing belong to C4. In the other modes nothing of them is lit, and a tap shows
## C4 with the choice instead of doing nothing.
func test_a_choice_of_c4s_camera_shows_c4() -> void:
	var taps := {"40 度": "38 度", "+25%": "+20%", "×1.00": "×1.10"}
	for mode: Rules.Mode in [Rules.Mode.C2, Rules.Mode.BASELINE]:
		for text: String in taps:
			_stage.set_mode(mode)
			_preview.menu().refresh()
			for title: String in ["38 度", "40 度", "+20%", "+25%", "×1.10", "×1.00"]:
				assert_false(_button(title).button_pressed, "%s looks active" % title)
			_press(text)
			assert_eq([_stage.army.mode(), _stage.plan.mode], [Rules.Mode.C4, Rules.Mode.C4], text)
			assert_true(_button(text).button_pressed)
			_press(taps[text])


func test_back_closes_one_thing_at_a_time() -> void:
	_preview.open_menu(true)
	_preview.table().visible = true
	assert_true(_preview.go_back())
	assert_false(_preview.table().visible)
	assert_true(_preview.menu().visible)
	assert_true(_preview.go_back())
	assert_false(_preview.menu().visible)
	assert_false(_preview.go_back(), "nothing left: the app may close")


func test_the_old_prototype_opens_and_closes() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X
	_press("開啟舊版")
	assert_false(_stage.visible)
	assert_eq(get_viewport().msaa_3d, Viewport.MSAA_DISABLED)
	await wait_process_frames(2)
	assert_true(_preview.go_back())
	await wait_process_frames(2)
	assert_true(_stage.visible)
	assert_true(_stage.camera.current)
	assert_eq(get_viewport().msaa_3d, Viewport.MSAA_2X)


func test_capture_arguments() -> void:
	var good := Args.new()
	var line := (
		"--out x --model lite --mode c2 --count 100 --clip Run --env lane --orbit 90,2,1"
		+ " --size 720x1280 --frames 5 --fps 60 --seed 7 --overlay --menu 2 --scenario gate"
	)
	assert_eq(good.read(line.split(" ")), "")
	assert_eq([good.count, good.frames, good.fps, good.rng_seed], [100, 5, 60, 7])
	assert_eq(good.size, Vector2i(720, 1280))
	assert_eq(good.orbit, Vector3(90, 2, 1))
	assert_eq(good.apply(_preview), "")
	assert_eq(_stage.model, Models.Model.LITE)
	assert_eq(_stage.army.mode(), Rules.Mode.C2)
	assert_eq(_stage.army.real_count(), 100)
	assert_eq(_stage.view, Stage.View.ORBIT)
	assert_eq(_stage.env, Stage.Env.LANE)
	assert_true(_stage.overlay.visible)
	assert_eq(_preview.menu().current_tab(), 2)
	for bad: String in [
		"--model lite",
		"--out x --model r9",
		"--out x --count many",
		"--out x --count 301",
		"--out x --fps 25",
		"--out x --size big",
		"--out x --wings",
		"--out x --wings 2",
		"--out x --scenario party",
		"--out",
	]:
		assert_ne(Args.new().read(bad.split(" ")), "", bad)


func test_the_real_models_play_in_the_preview() -> void:
	Models.folder = Models.FOLDER
	var real := Models.new()
	Models.folder = "res://no_such_folder/"
	for model: Models.Model in [Models.Model.LITE, Models.Model.STANDARD]:
		if not ResourceLoader.exists(Models.FOLDER + Models.FILES[model]):
			pending("%s is not exported yet" % Models.FILES[model])
			continue
		Models.folder = Models.FOLDER
		var bank := real.bank(model)
		Models.folder = "res://no_such_folder/"
		assert_not_null(bank, real.problem(model))
		_stage.models.adopt(model, bank)
		assert_true(_stage.set_model(model))
		_play(30)
		for clip: String in ["Aim", "RunAim"]:
			for at in _stage.models.muzzles(model, clip):
				assert_between(at.y, 0.2, 0.7, "%s holds the gun at chest height" % clip)
				assert_lt(at.z, -0.1, "%s points it up the lane" % clip)
