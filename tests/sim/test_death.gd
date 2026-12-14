extends GutTest
## Deaths and defeat: enemies and soldiers at 0 hp are removed with an event; losing every
## soldier (and the reserve) ends the run.


func test_enemy_dies_after_enough_hits() -> void:
	var w := SimTestKit.world({"battle.arena.spawn_z": -9.0, "enemies.enemies.0.speed": 0.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.drain(w)
	# 30 hp, 10 damage per hit, 2 shots/s: dead after the third hit, before the fourth shot.
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_count == 0, 600)
	var events := SimTestKit.drain(w)
	assert_eq(w.enemy_count, 0)
	assert_eq(w.kills, 1)
	assert_eq(w.shots_fired, 3)
	assert_eq(events.count_of(SimEventBuffer.Kind.ENEMY_HIT), 3)
	assert_eq(events.count_of(SimEventBuffer.Kind.ENEMY_KILLED), 1)


func test_hit_marks_the_enemy_for_the_hit_flash() -> void:
	var w := SimTestKit.world({"battle.arena.spawn_z": -9.0, "enemies.enemies.0.speed": 0.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_hp[0] < 30.0, 600)
	assert_eq(w.enemy_last_hit_step[0], w.step_index)


func test_soldier_dies_when_hp_reaches_zero() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 1, 1)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.drain(w)
	# melee 10/s against 100 hp: one soldier falls after about 10 s of contact.
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.soldier_count < 2)
	assert_eq(w.soldier_count, 1)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.SOLDIER_KILLED), 1)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_losing_every_soldier_ends_the_run() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 3))
	SimTestKit.drain(w)
	var steps := SimTestKit.run_until(
		w, func(x: SimWorld) -> bool: return x.phase == SimWorld.Phase.LOST
	)
	assert_gt(steps, 0)
	assert_eq(w.soldier_count, 0)
	var events := SimTestKit.drain(w)
	assert_eq(events.count_of(SimEventBuffer.Kind.RUN_ENDED), 1)


func test_world_is_frozen_after_defeat() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 3))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.phase == SimWorld.Phase.LOST)
	var hash_at_defeat := w.state_hash()
	SimTestKit.run(w, 120, SimTestKit.input(1.0, 5))
	assert_eq(w.state_hash(), hash_at_defeat)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.RUN_ENDED), 1)
