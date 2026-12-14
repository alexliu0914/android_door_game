extends GutTest

var _adapter: InputAdapter


func before_each() -> void:
	_adapter = autofree(InputAdapter.new())
	_adapter.drag_scale = 0.01


func test_drag_moves_by_relative_distance_times_scale() -> void:
	_adapter.handle_event(_touch(0, true))
	_adapter.handle_event(_drag(0, 150.0))
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), 1.5, 0.0001)


func test_consume_resets_accumulated_drag() -> void:
	_adapter.handle_event(_drag(0, -80.0))
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), -0.8, 0.0001)
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), 0.0, 0.0001)


func test_second_finger_does_not_steer() -> void:
	_adapter.handle_event(_touch(0, true))
	_adapter.handle_event(_touch(1, true))
	_adapter.handle_event(_drag(1, 300.0))
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), 0.0, 0.0001)


func test_lifting_first_finger_hands_control_to_next_touch() -> void:
	_adapter.handle_event(_touch(0, true))
	_adapter.handle_event(_touch(0, false))
	_adapter.handle_event(_touch(1, true))
	_adapter.handle_event(_drag(1, 100.0))
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), 1.0, 0.0001)


func test_mouse_moves_only_while_left_button_held() -> void:
	_adapter.handle_event(_mouse_motion(200.0, 0))
	_adapter.handle_event(_mouse_motion(50.0, MOUSE_BUTTON_MASK_LEFT))
	assert_almost_eq(_adapter.consume_lateral_delta(0.0), 0.5, 0.0001)


func test_block_is_clamped_inside_lane() -> void:
	assert_eq(BootView.clamp_to_lane(10.0, 9.0, 1.0), 4.0)
	assert_eq(BootView.clamp_to_lane(-10.0, 9.0, 1.0), -4.0)
	assert_eq(BootView.clamp_to_lane(1.25, 9.0, 1.0), 1.25)


func test_status_line_shows_version_and_rounded_fps() -> void:
	assert_eq(DebugOverlay.format_status("0.0.1", 59.6), "v0.0.1   60 FPS")


func _touch(index: int, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	return event


func _drag(index: int, dx: float) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.relative = Vector2(dx, 0.0)
	return event


func _mouse_motion(dx: float, mask: int) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(dx, 0.0)
	event.button_mask = mask
	return event
