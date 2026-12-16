extends GutTest
## EnemySim: enemies advance at speed + scroll, stop at the first soldier they touch and hit it
## at melee_dps, and leave the lane once past despawn_z.


func test_enemy_advances_at_speed_plus_scroll() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.scroll_speed": 1.5})
	w.step(SimTestKit.input(0.0, 1))
	var start_z := w.enemy_z[0]
	SimTestKit.run(w, 60)
	assert_almost_eq(w.enemy_z[0] - start_z, 2.0 + 1.5, 0.001)


func test_enemy_stops_at_contact_and_deals_melee_damage() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1))
	var steps := SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.soldier_hp[0] < 100.0)
	assert_gt(steps, 0, "enemy should reach the squad")
	var contact_z := w.enemy_z[0]
	SimTestKit.run(w, 60)
	assert_almost_eq(w.enemy_z[0], contact_z, 0.0001, "enemy stays put while fighting")
	# melee_dps 10 for 1 s (61 steps of damage including the first contact step).
	assert_almost_eq(w.soldier_hp[0], 100.0 - 10.0 * 61.0 / 60.0, 0.01)
	# Enemy radius 0.3 + soldier radius 0.2, reach 0.15: stops between 0.5 and 0.65 m ahead.
	assert_between(w.soldier_z[0] - contact_z, 0.5, 0.65)


func test_enemy_that_misses_the_squad_leaves_without_a_kill() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.despawn_z": 5.0})
	w.step(SimTestKit.input(0.0, 1))
	w.step(SimTestKit.input(3.0))
	SimTestKit.drain(w)
	SimTestKit.run(w, SimTestKit.seconds(20.0))
	assert_eq(w.enemy_count, 0)
	assert_eq(w.enemies_escaped, 1)
	assert_eq(w.kills, 0)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.ENEMY_KILLED), 0)
	assert_eq(w.soldier_hp[0], 100.0)


func test_invincible_input_prevents_soldier_damage() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1, true))
	SimTestKit.run(w, SimTestKit.seconds(20.0), SimTestKit.input(0.0, 0, true))
	assert_eq(w.soldier_hp[0], 100.0)
	assert_eq(w.enemy_count, 1)


func test_waves_release_their_enemies_on_the_level_schedule() -> void:
	# P3-2 replaced P1's fixed-rhythm spawner: 3 waves from 1 s to the boss at 10 s, every 3 s,
	# each of reference 90 x ttk 1 / dummy hp 30 = 3 enemies.
	var w := (
		SimTestKit
		. world(
			{
				"levels.levels.0.duration": 10.0,
				"levels.levels.0.waves.count": 3,
				"levels.levels.0.waves.first_at": 1.0,
				"levels.levels.0.waves.ttk": 1.0,
				"units.units.0.damage": 0,
			}
		)
	)
	SimTestKit.run(w, SimTestKit.seconds(0.99))
	assert_eq(w.enemies_spawned, 0)
	# Waves at 1 s, 4 s and 7 s; stop at 7.1 s, before the boss.
	SimTestKit.run(w, SimTestKit.seconds(6.1), SimTestKit.input(0.0, 0, true))
	assert_eq(w.enemies_spawned, 3 + 3 + 3)


func test_fast_small_enemy_cannot_step_through_a_soldier() -> void:
	# Each step moves (30 + 20) / 60 = 0.83 m, wider than the whole 0.2 m contact window, so
	# checking only the end positions would let the enemy pass the soldier untouched.
	_assert_fast_small_enemy_fights(0.0)


func test_fast_small_enemy_with_melee_reach_still_fights() -> void:
	# With reach 0.1 the window's front edge does not survive float32 storage exactly; an
	# enemy parked on that edge would never count as touching.
	_assert_fast_small_enemy_fights(0.1)


func _assert_fast_small_enemy_fights(reach: float) -> void:
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.damage": 0,
				"units.units.0.radius": 0.05,
				"enemies.enemies.0.radius": 0.05,
				"enemies.enemies.0.speed": 30.0,
				"battle.arena.scroll_speed": 20.0,
				"battle.arena.melee_reach": reach,
				# Lands 0.4 m short of the soldier, then 0.43 m past it on the next step.
				"battle.arena.spawn_z": -30.4,
			}
		)
	)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	assert_eq(w.enemies_escaped, 0, "enemy must not pass through the soldier")
	assert_eq(w.enemy_count, 1)
	assert_lt(w.soldier_hp[0], 100.0, "enemy should stop and fight")
