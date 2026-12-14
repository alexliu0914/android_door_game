extends GutTest
## view/ and ui/ get read-only access to SimWorld (ARCHITECTURE.md section 2): changing what a
## property returns must never change the simulation.


func test_writing_to_returned_arrays_does_not_change_the_world() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1))
	var before := w.state_hash()
	var xs := w.enemy_x
	xs[0] = 123.0
	w.enemy_hp[0] = 0.0
	w.soldier_hp[0] = 0.0
	w.soldier_x[0] = -4.0
	w.projectile_z.fill(0.0)
	assert_eq(w.state_hash(), before)
	assert_ne(w.enemy_x[0], 123.0)


func test_assigning_scalar_properties_is_ignored() -> void:
	var w := SimTestKit.world()
	var before := w.state_hash()
	w.squad_x = 3.0
	w.phase = SimWorld.Phase.LOST
	w.step_index = 99
	assert_eq(w.state_hash(), before)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_army_numbers_cannot_be_assigned_from_outside() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 301)
	var before := w.state_hash()
	w.atk_bonus = 3.0
	w.spd_bonus = 3.0
	w.range_bonus = 3.0
	w.reserve_count = 0
	w.soldier_total = 1
	w.power = 1.0
	assert_eq(w.state_hash(), before)
	assert_eq([w.atk_bonus, w.spd_bonus, w.range_bonus], [0.0, 0.0, 0.0])
	assert_eq([w.reserve_count, w.soldier_total], [2, 302])


func test_run_config_cannot_change_after_creation() -> void:
	var config := RunConfig.new(42, RunConfig.Mode.STRESS, 7)
	config.run_seed = 1
	config.mode = RunConfig.Mode.BATTLE
	config.extra_soldiers = 0
	assert_eq([config.run_seed, config.mode, config.extra_soldiers], [42, RunConfig.Mode.STRESS, 7])


func test_drained_events_belong_to_the_caller() -> void:
	var w := SimTestKit.world({"battle.arena.spawn_z": -9.0, "enemies.enemies.0.speed": 0.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.kills == 1, 600)
	var mine := SimTestKit.drain(w)
	assert_gt(mine.count, 0)
	mine.clear()
	SimTestKit.run(w, 10)
	assert_eq(w.kills, 1)
	assert_eq(SimTestKit.drain(w).count, 0, "the world kept its own, empty, buffer")
