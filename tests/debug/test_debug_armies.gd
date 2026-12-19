extends GutTest
## The Debug Menu's boss-fight armies (P4-A5): one button per case of the acceptance list, and the
## command reaches the sim for one step only. Sim side: tests/sim/test_boss_refill_state.gd.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")


func test_debug_menu_offers_the_armies_for_each_reinforcement_case() -> void:
	var fields: Array = DebugMenu.ARMIES.map(func(a: Vector2i) -> int: return a.x)
	var reserves: Array = DebugMenu.ARMIES.map(func(a: Vector2i) -> int: return a.y)
	assert_has(reserves, 0, "nobody to send")
	assert_true(reserves.any(func(r: int) -> bool: return r > 0 and r < 90), "fewer than 90")
	assert_true(reserves.any(func(r: int) -> bool: return r >= 90), "a full reinforcement")
	assert_has(fields, 300, "a full field, for the delayed refill")
	var menu := DebugMenu.new()
	add_child_autofree(menu)
	watch_signals(menu)
	var wanted := "%d＋%d" % [DebugMenu.ARMIES[2].x, DebugMenu.ARMIES[2].y]
	for b: Button in menu.find_children("*", "Button", true, false):
		if b.text == wanted:
			b.pressed.emit()
	assert_signal_emitted_with_parameters(
		menu, "army_requested", [DebugMenu.ARMIES[2].x, DebugMenu.ARMIES[2].y]
	)


func test_debug_army_reaches_the_sim_once_and_not_the_next_run() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var menu := app.get_node("DebugMenu")
	menu.invincible_toggled.emit(true)
	menu.boss_requested.emit()
	menu.army_requested.emit(30, 40)
	await wait_process_frames(3)
	assert_true(app.world().boss.active)
	assert_eq(app.world().reserve_count + app.world().soldier_count, 70, "nobody made or lost")
	assert_lte(app.world().reserve_count, 40)
	menu.army_requested.emit(30, 0)
	app.start_run(RunConfig.Mode.BATTLE)
	await wait_process_frames(3)
	assert_gt(app.world().soldier_count, 0)
	assert_ne(app.world().soldier_count + app.world().reserve_count, 30, "a new run starts clean")
