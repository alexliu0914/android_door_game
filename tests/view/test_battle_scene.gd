extends GutTest
## The battle scene end to end, headless: input reaches the sim, the camera frames the fight,
## entities are batched (no node per entity), defeat shows the restart screen, and the stress
## switch works. Visual and audio quality are for the phone acceptance list.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")

var _app: BattleApp


func before_each() -> void:
	_app = BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(_app)
	await wait_process_frames(3)


func test_drag_moves_the_squad_sideways() -> void:
	var start := _app.world().squad_x
	_drag(40.0)
	await wait_process_frames(4)
	assert_gt(_app.world().squad_x, start)


func test_squad_stays_inside_lane_after_long_drags() -> void:
	_drag(100000.0)
	await wait_process_frames(4)
	var w := _app.world()
	for x in w.soldier_x:
		assert_lte(x, w.lane_width * 0.5)
	_drag(-200000.0)
	await wait_process_frames(4)
	for x in _app.world().soldier_x:
		assert_gte(x, -_app.world().lane_width * 0.5)


func test_camera_frames_squad_low_and_spawn_line_above_it() -> void:
	# P3-12 (D23): the squad sits 15-20% above the bottom edge and the camera looks far up the
	# lane, so the enemies' spawn line is in the upper third.
	var camera := _app.get_node("BattleView/Camera3D") as Camera3D
	var screen := _app.get_viewport().get_visible_rect().size
	var w := _app.world()
	var centre := Vector3.ZERO
	for i in w.soldier_count:
		centre += Vector3(w.soldier_x[i], 0.0, w.soldier_z[i]) / w.soldier_count
	var squad := camera.unproject_position(centre)
	var spawn := camera.unproject_position(Vector3(0.0, 0.0, -40.0))
	assert_false(camera.is_position_behind(centre))
	assert_between(squad.y, screen.y * 0.8, screen.y * 0.85, "squad in the lowest 15-20%")
	assert_between(spawn.y, 0.0, screen.y * 0.34, "enemies come from far up the lane")
	for side in [-4.5, 4.5]:
		assert_between(camera.unproject_position(Vector3(side, 0.0, 0.0)).x, 0.0, screen.x)


func test_full_width_drag_spans_more_than_the_lane() -> void:
	var adapter := _app.get_node("InputAdapter") as InputAdapter
	var width := _app.get_viewport().get_visible_rect().size.x
	assert_gt(adapter.drag_scale * width, _app.world().lane_width)


func test_hud_shows_project_version() -> void:
	var label := _app.get_node("DebugOverlay/Margin/Label") as Label
	await wait_seconds(0.3)
	var version := str(ProjectSettings.get_setting("application/config/version"))
	assert_string_starts_with(label.text, "v%s " % version)


func test_entities_are_batched_not_nodes() -> void:
	var nodes_before := _count_nodes(_app)
	_app.game_speed = 4.0
	_app.get_node("DebugMenu").spawn_requested.emit(200)
	await wait_until(func() -> bool: return _app.world().kills > 3, 20.0)
	assert_gt(_app.world().enemy_count, 50)
	assert_eq(_count_nodes(_app), nodes_before, "spawning and killing must not add nodes")
	var counts := []
	for child in _app.get_node("BattleView").get_children():
		if child is EntityRenderer:
			counts.append((child as EntityRenderer).multimesh.visible_instance_count)
	var w := _app.world()
	assert_has(counts, w.enemy_count)
	var soldiers := _app.get_node("BattleView/Army/Soldiers") as SoldierRenderer
	assert_gte(soldiers.multimesh.visible_instance_count, ArmyGrid.drawn_count(w.soldier_count))


func test_defeat_shows_restart_and_restart_starts_a_new_run() -> void:
	var fail := _app.get_node("ResultPanel") as ResultPanel
	var first_seed := _app.world().run_seed
	_app.game_speed = 4.0
	_app.get_node("DebugMenu").spawn_requested.emit(300)
	await wait_until(func() -> bool: return fail.visible, 30.0)
	assert_eq(_app.world().phase, SimWorld.Phase.LOST)
	assert_true(fail.visible)
	fail.restart_requested.emit()
	await wait_process_frames(2)
	assert_false(fail.visible)
	assert_eq(_app.world().phase, SimWorld.Phase.RUNNING)
	assert_ne(_app.world().run_seed, first_seed)
	assert_eq(_app.world().soldier_count, DataRegistry.load_dir().battle.start_soldiers)


func test_battlefield_stands_still_after_defeat() -> void:
	var fail := _app.get_node("ResultPanel") as ResultPanel
	_app.game_speed = 4.0
	_app.get_node("DebugMenu").spawn_requested.emit(300)
	await wait_until(func() -> bool: return fail.visible, 30.0)
	assert_gt(_app.world().enemy_count, 0)
	# Uneven speed makes each frame end at a different point between two sim steps.
	_app.game_speed = 0.37
	var drawn: Array[PackedFloat32Array] = []
	for frame in 6:
		await wait_process_frames(1)
		var buffers := PackedFloat32Array()
		for child in _app.get_node("BattleView").get_children():
			if child is EntityRenderer:
				buffers.append_array((child as EntityRenderer).multimesh.buffer)
		drawn.append(buffers)
	for frame in range(1, drawn.size()):
		assert_true(drawn[frame] == drawn[0], "frame %d differs from the first" % frame)


func test_stress_switch_enters_and_leaves_the_stress_scenario() -> void:
	var hud := _app.get_node("BattleHud") as BattleHud
	hud.stress_toggled.emit()
	await wait_process_frames(3)
	var w := _app.world()
	assert_eq(w.mode, RunConfig.Mode.STRESS)
	assert_eq(w.soldier_count, 300)
	assert_eq(w.enemy_count, 500)
	assert_gte(w.projectile_count, 1000)
	hud.stress_toggled.emit()
	await wait_process_frames(2)
	assert_eq(_app.world().mode, RunConfig.Mode.BATTLE)


func test_debug_menu_opens_with_three_fingers_in_debug_builds() -> void:
	var menu := _app.get_node("DebugMenu") as DebugMenu
	assert_false(menu.is_open())
	for i in 3:
		menu._input(_touch(i, true))
	assert_true(menu.is_open())
	for i in 3:
		menu._input(_touch(i, false))
	for i in 3:
		menu._input(_touch(i, true))
	assert_false(menu.is_open())


func test_debug_invincibility_reaches_the_sim() -> void:
	_app.get_node("DebugMenu").invincible_toggled.emit(true)
	_app.game_speed = 4.0
	_app.get_node("DebugMenu").spawn_requested.emit(300)
	# 8 s of game time: the enemies reach the squad (8 m/s from 40 m), the first gate (at 9 s,
	# which invincibility does not cover, D23 starts with one soldier) does not yet.
	await wait_seconds(2.0)
	assert_eq(_app.world().phase, SimWorld.Phase.RUNNING)
	for hp in _app.world().soldier_hp:
		assert_eq(hp, 100.0)


func test_debug_button_skips_to_the_boss() -> void:
	assert_false(_app.world().boss.active)
	_app.get_node("DebugMenu").boss_requested.emit()
	await wait_process_frames(3)
	assert_eq(_app.world().phase, SimWorld.Phase.BOSS)
	assert_true(_app.world().boss.active)
	assert_eq(_app.world().scroll_speed, 0.0)


func test_debug_menu_forces_a_boss_attack_and_holds_it_still() -> void:
	var menu := _app.get_node("DebugMenu")
	menu.boss_attack_selected.emit(BossAttack.Force.JUMP)
	menu.boss_hold_toggled.emit(true)
	menu.invincible_toggled.emit(true)
	menu.boss_requested.emit()
	_app.game_speed = 4.0
	var warned := func() -> bool: return _app.world().boss.state == BossSim.State.TELEGRAPH
	await wait_until(warned, 10.0)
	assert_eq(_app.world().boss.attack_kind, BossAttack.Kind.JUMP)
	var x := _app.world().boss.x
	var resting := func() -> bool: return _app.world().boss.state == BossSim.State.REST
	await wait_until(resting, 10.0)
	x = _app.world().boss.x
	await wait_process_frames(20)
	if _app.world().boss.state == BossSim.State.REST:
		assert_eq(_app.world().boss.x, x, "held still between attacks")


func _drag(dx: float) -> void:
	var adapter := _app.get_node("InputAdapter") as InputAdapter
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2(dx, 0.0)
	adapter.handle_event(drag)


func _touch(index: int, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	return event


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n
