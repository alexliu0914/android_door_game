extends GutTest
## LevelDirector (P3-2, ARCHITECTURE.md 4.10): the level's schedule of waves and gate rows, the
## power curve that scales enemies and gate costs, and the switch to the boss.

const LEVEL := "levels.levels.0."


func _world(overrides: Dictionary = {}, mode: int = RunConfig.Mode.BATTLE) -> SimWorld:
	return SimTestKit.world(overrides, mode)


func _run_seconds(w: SimWorld, seconds: float, input: SimInput = null) -> void:
	SimTestKit.run(w, SimTestKit.seconds(seconds), input)


func test_a_wave_holds_expected_power_times_ttk_of_hit_points() -> void:
	# reference 90, ttk 4, dummy hp 30: 90 x 4 / 30 = 12 enemies.
	var w := _world({LEVEL + "waves.count": 1, LEVEL + "waves.first_at": 0.0})
	SimTestKit.run(w, 1)
	assert_eq(w.enemy_count, 12)


func test_enemy_hit_points_follow_hp_scale() -> void:
	# end_power 10x start: halfway, hp_scale is sqrt(10).
	var w := _world(
		{
			LEVEL + "duration": 100.0,
			LEVEL + "end_power": 900.0,
			LEVEL + "waves.count": 2,
			LEVEL + "waves.first_at": 0.0,
		}
	)
	var guarded := SimTestKit.input(0.0, 0, true)
	w.step(guarded)
	assert_almost_eq(w.enemy_hp[0], 30.0, 0.05, "p = 0: base hit points")
	_run_seconds(w, 50.05, guarded)
	assert_almost_eq(w.level.hp_scale, sqrt(10.0), 0.02)
	var hp := w.enemy_hp
	assert_almost_eq(hp[hp.size() - 1], 30.0 * sqrt(10.0), 0.2, "p = 0.5")


func test_debug_spawns_use_the_current_hp_scale() -> void:
	var w := _world({LEVEL + "duration": 100.0, LEVEL + "end_power": 900.0})
	_run_seconds(w, 50.0)
	w.step(SimTestKit.input(0.0, 1))
	assert_almost_eq(w.enemy_hp[0], 30.0 * sqrt(10.0), 0.1)


func test_growth_gate_cost_does_not_follow_hp_scale() -> void:
	# D23: a growth gate costs growth.fill_seconds of the army's own fire, so level progress only
	# matters through the army, not through hp_scale (P3 first used level_hp x hp_scale(p)).
	var w := _world({LEVEL + "duration": 100.0, LEVEL + "end_power": 900.0})
	var before := GateRowSim.level_hp(SimTestKit.state(w), 10)
	_run_seconds(w, 50.0, SimTestKit.input(0.0, 0, true))
	assert_eq(GateRowSim.level_hp(SimTestKit.state(w), 10), before)


func test_boss_starts_when_the_level_time_is_up() -> void:
	var w := _world({LEVEL + "duration": 10.0})
	_run_seconds(w, 9.9)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)
	assert_false(w.level.boss_started)
	_run_seconds(w, 0.2)
	assert_eq(w.phase, SimWorld.Phase.BOSS)
	assert_true(w.level.boss_started)
	assert_almost_eq(w.level.progress, 1.0, 1e-6)


func test_skip_to_boss_starts_the_boss_at_once() -> void:
	var w := _world()
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	assert_eq(w.phase, SimWorld.Phase.BOSS)


func test_the_world_stops_scrolling_for_the_boss() -> void:
	var w := _world(
		{
			"battle.arena.scroll_speed": 2.0,
			LEVEL + "gate_rows.count": 1,
			LEVEL + "gate_rows.first_at": 0.0,
		}
	)
	_run_seconds(w, 5.0)
	assert_gt(w.gate_count, 0, "a row is on its way")
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	assert_eq(w.phase, SimWorld.Phase.BOSS)
	assert_eq(w.gate_count, 0, "no gates during the boss fight")
	assert_eq(w.scroll_speed, 0.0)
	var scrolled := w.scroll_distance
	_run_seconds(w, 1.0)
	assert_eq(w.scroll_distance, scrolled)


func test_enemies_walk_at_their_own_speed_once_the_world_stops() -> void:
	var w := _world({"battle.arena.scroll_speed": 2.0, LEVEL + "duration": 10.0})
	_run_seconds(w, 10.1)
	w.step(SimTestKit.input(0.0, 1))
	var z0 := w.enemy_z[0]
	SimTestKit.run(w, 60)
	# dummy speed 2 m/s, no scroll.
	assert_almost_eq(w.enemy_z[0] - z0, 2.0, 0.01)


func test_no_waves_or_rows_after_the_boss_starts() -> void:
	var w := _world(
		{
			LEVEL + "duration": 10.0,
			LEVEL + "waves.count": 1,
			LEVEL + "waves.first_at": 9.0,
			LEVEL + "gate_rows.count": 0,
		}
	)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	_run_seconds(w, 12.0)
	assert_eq(w.enemies_spawned, 0)
	assert_eq(w.gate_count, 0)
	w.step(SimTestKit.input(0.0, 0, false, true))
	assert_eq(w.gate_count, 0, "a debug gate row is ignored during the boss fight")


func test_stress_mode_runs_no_level() -> void:
	var w := _world(
		{LEVEL + "duration": 10.0, LEVEL + "waves.count": 5, LEVEL + "waves.first_at": 0.0},
		RunConfig.Mode.STRESS
	)
	_run_seconds(w, 11.0)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)
	assert_eq(w.gate_count, 0)


func test_run_config_picks_the_level() -> void:
	var docs := SimTestKit.docs()
	var second: Dictionary = docs["levels"]["levels"][0].duplicate(true)
	second["id"] = "second"
	second["duration"] = 42.0
	docs["levels"]["levels"].append(second)
	var reg := DataRegistry.from_dicts(docs)
	assert_true(reg.is_valid(), str(reg.errors))
	var w := SimWorld.new(RunConfig.new(1, RunConfig.Mode.BATTLE, 0, "second"), reg)
	assert_eq(w.level.duration, 42.0)
	assert_eq(w.level.level_id, "second")
	var first := SimWorld.new(RunConfig.new(1), reg)
	assert_eq(first.level.level_id, "test_level", "the first level by default")


func test_an_unknown_level_id_is_reported_not_swallowed() -> void:
	# assert() is stripped from release builds; a typo must still leave an error in the log.
	var w := SimWorld.new(
		RunConfig.new(1, RunConfig.Mode.BATTLE, 0, "no_such"), SimTestKit.registry()
	)
	assert_push_error("no level 'no_such' in levels.json")
	assert_eq(w.level.level_id, "test_level", "it still plays the first level")
