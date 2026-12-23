extends GutTest
## The R5 prototype under a finger (P4-A6.0-R5-3): real touch events through the window, so what
## lies over what, scrolling and the squad's steering are tested together.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")

var _preview: Preview
var _stage: Stage


## Without a touch screen a ScrollContainer ignores drags, and a rolling finger could not fail.
func before_all() -> void:
	Input.emulate_touch_from_mouse = true
	assert_true(DisplayServer.is_touchscreen_available())


func after_all() -> void:
	Input.emulate_touch_from_mouse = false


func before_each() -> void:
	Models.folder = "res://no_such_folder/"
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	add_child_autofree(_preview)
	Models.folder = Models.FOLDER
	_stage = _preview.stage()
	_preview.open_menu(true)
	# Wrapped notes know their height only after a frame or two.
	await wait_process_frames(4)


## Window pixels of a point of the 1080 wide layout.
func _window(at: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * at


func _finger(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = _window(at)
	event.pressed = down
	Input.parse_input_event(event)
	await wait_process_frames(1)


## Puts the finger down, moves it by `by` in `steps` and takes it away.
func _swipe(from: Vector2, by: Vector2, steps: int = 4) -> void:
	await _finger(from, true)
	for i in steps:
		var event := InputEventScreenDrag.new()
		event.position = _window(from + by * (i + 1) / steps)
		event.relative = _window(by / steps) - _window(Vector2.ZERO)
		Input.parse_input_event(event)
		await wait_process_frames(1)
	await _finger(from + by, false)
	await wait_process_frames(1)


func _middle(text: String) -> Vector2:
	for found in _preview.find_children("*", "Button", true, false):
		var button := found as Button
		if button.text == text and button.is_visible_in_tree():
			return button.get_global_rect().get_center()
	fail_test("no button %s in sight" % text)
	return Vector2.ZERO


func test_a_tap_counts_although_the_finger_rolls() -> void:
	for roll: Vector2 in [Vector2.ZERO, Vector2(0, 2), Vector2(0, -12), Vector2(8, 16)]:
		_stage.set_count(30)
		await _swipe(_middle("50"), roll)
		assert_eq(_stage.army.real_count(), 50, "finger rolled by %s" % roll)


func test_a_drag_from_a_button_scrolls_and_presses_nothing() -> void:
	_preview.menu().fit(320.0)
	await wait_process_frames(2)
	var scroll := _preview.menu().find_children("*", "ScrollContainer", true, false)[0]
	_stage.set_count(30)
	await _swipe(_middle("50"), Vector2(0, -120), 8)
	assert_gt((scroll as ScrollContainer).scroll_vertical, 40)
	assert_eq(_stage.army.real_count(), 30)
	assert_eq(_stage.army.target_x, 0.0, "nor does it steer")


func test_the_free_picture_steers_and_the_panels_do_not() -> void:
	await _swipe(_middle("數據"), Vector2(120, 0))
	assert_eq(_stage.army.target_x, 0.0, "a thumb slipping off a button of the bar")
	await _swipe(_middle("鏡頭"), Vector2(120, 0))
	assert_eq(_stage.army.target_x, 0.0, "or off a tab")
	var size := get_viewport().get_visible_rect().size
	var bar := _middle("數據").y
	var above := _preview.menu().get_global_rect().position.y - 60.0
	for from: Vector2 in [
		Vector2(size.x * 0.4, size.y * 0.8),
		Vector2(size.x * 0.45, bar),
		Vector2(size.x * 0.4, above)
	]:
		_stage.army.target_x = 0.0
		await _swipe(from, Vector2(120, 0))
		assert_gt(_stage.army.target_x, 0.5, "from %s, with the menu open" % from)


func test_the_bar_and_the_tabs_answer_the_thumb() -> void:
	# Only the left two thirds: the test runner's own window lies over the rest.
	await _swipe(_middle("鏡頭"), Vector2(3, 6))
	assert_eq(_preview.menu().current_tab(), 2)
	await _swipe(_middle("選單"), Vector2(-4, 5))
	assert_false(_preview.menu().visible, "one tap leaves only the slim bar")
	await _swipe(_middle("選單"), Vector2(2, -5))
	assert_true(_preview.menu().visible)
	assert_eq(_preview.menu().current_tab(), 2, "on the page it was left on")
	_preview.menu().open_tab(4)
	await wait_process_frames(3)
	await _swipe(_middle("Boss 衝撞"), Vector2(0, 4))
	assert_false(_preview.menu().visible, "the road is free for the boss")
	assert_true(_stage.is_playing())


func test_hidden_panels_let_the_thumb_steer_and_return_on_a_tap() -> void:
	var size := get_viewport().get_visible_rect().size
	var free := Vector2(size.x * 0.4, size.y * 0.85)
	_preview.set_ui_visible(false)
	await _swipe(free, Vector2(120, 0))
	assert_false(_preview.ui_visible(), "a drag leaves the picture clean")
	assert_gt(_stage.army.target_x, 0.5)
	await _swipe(free, Vector2(0, 4))
	assert_true(_preview.ui_visible())


func test_drags_in_the_old_prototype_do_not_reach_the_squad() -> void:
	_preview.menu().asked.emit(&"old")
	await wait_process_frames(2)
	await _swipe(Vector2(500, 900), Vector2(300, 0))
	assert_true(_preview.go_back())
	await wait_process_frames(3)
	assert_eq(_stage.army.target_x, 0.0)
