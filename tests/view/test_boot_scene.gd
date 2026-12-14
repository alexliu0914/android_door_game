extends GutTest

const BOOT_SCENE := preload("res://scenes/boot.tscn")

var _boot: BootView


func before_each() -> void:
	_boot = BOOT_SCENE.instantiate() as BootView
	add_child_autofree(_boot)
	await wait_process_frames(2)


func test_drag_moves_block_sideways() -> void:
	var block := _boot.get_node("Block") as Node3D
	var start_x := block.position.x
	_drag(_boot, 40.0)
	await wait_process_frames(2)
	assert_gt(block.position.x, start_x)


func test_block_stays_inside_lane_after_long_drag() -> void:
	var block := _boot.get_node("Block") as Node3D
	_drag(_boot, 100000.0)
	await wait_process_frames(2)
	assert_almost_eq(block.position.x, (_boot.lane_width - 1.0) * 0.5, 0.0001)
	_drag(_boot, -200000.0)
	await wait_process_frames(2)
	assert_almost_eq(block.position.x, -(_boot.lane_width - 1.0) * 0.5, 0.0001)


func test_camera_looks_down_at_block_in_lower_half_of_screen() -> void:
	var camera := _boot.get_node("Camera3D") as Camera3D
	var block := _boot.get_node("Block") as Node3D
	var screen := _boot.get_viewport().get_visible_rect().size
	var at := camera.unproject_position(block.global_position)
	assert_false(camera.is_position_behind(block.global_position))
	assert_between(at.x, 0.0, screen.x)
	assert_between(at.y, screen.y * 0.5, screen.y)


func test_full_width_drag_spans_more_than_the_lane() -> void:
	var adapter := _boot.get_node("InputAdapter") as InputAdapter
	var width := _boot.get_viewport().get_visible_rect().size.x
	assert_gt(adapter.drag_scale * width, _boot.lane_width)


func test_lane_mesh_matches_lane_width() -> void:
	var lane := _boot.get_node("Lane") as MeshInstance3D
	assert_eq((lane.mesh as PlaneMesh).size.x, _boot.lane_width)


func test_hud_shows_project_version() -> void:
	var label := _boot.get_node("DebugOverlay/Margin/Label") as Label
	await wait_seconds(0.3)
	assert_string_starts_with(
		label.text, "v%s " % ProjectSettings.get_setting("application/config/version")
	)


func _drag(boot: BootView, dx: float) -> void:
	var adapter := boot.get_node("InputAdapter") as InputAdapter
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2(dx, 0.0)
	adapter.handle_event(drag)
