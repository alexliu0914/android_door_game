extends GutTest
## WeaponSim: soldiers fire straight ahead, only when an enemy on their bullet path is in range.
## Test squad: one rifle (range 10, 2 shots/s) at x=0, z=0; enemies walk 2 m/s from z=-30.


func test_does_not_fire_while_enemy_is_out_of_range() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1))
	# Enemy reaches z=-10 (range) after 10 s; stop well before that.
	SimTestKit.run(w, SimTestKit.seconds(9.5))
	assert_gt(w.enemy_count, 0)
	assert_lt(w.enemy_z[0], -10.0)
	assert_eq(w.shots_fired, 0)
	assert_eq(w.projectile_count, 0)


func test_fires_once_enemy_is_in_range() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_z[0] >= -9.9)
	SimTestKit.run(w, 2)
	assert_eq(w.shots_fired, 1)


func test_fire_rate_matches_unit_definition() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.spawn_z": -8.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	# 2 shots/s for 3 s, first shot at once: 6 or 7 depending on where the 3 s boundary lands.
	assert_between(w.shots_fired, 6, 7)


func test_no_enemies_means_no_fire() -> void:
	var w := SimTestKit.world()
	SimTestKit.run(w, SimTestKit.seconds(5.0))
	assert_eq(w.shots_fired, 0)


func test_does_not_fire_at_enemy_outside_its_lane_column() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.spawn_z": -8.0})
	# Spawning happens before the squad moves within a step, so the enemy appears at x=0 and the
	# squad is 3 m aside, outside the bullet's path, before anyone can fire.
	w.step(SimTestKit.input(3.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_almost_eq(w.enemy_x[0], 0.0, 0.001)
	assert_eq(w.shots_fired, 0)


func test_projectile_that_misses_disappears_after_its_range() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.fire_rate": 0.5,
				"battle.arena.spawn_z": -9.0,
				"enemies.enemies.0.speed": 0.0,
			}
		)
	)
	# Enemy at x=0, squad 0.45 m aside in the same step: the same lane column (so the soldier
	# fires) but wider than the 0.4 m hit radius.
	w.step(SimTestKit.input(0.45, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.shots_fired == 1)
	assert_eq(w.projectile_count, 1)
	# Range 10 m at 20 m/s is 0.5 s of flight.
	SimTestKit.run(w, SimTestKit.seconds(0.55))
	assert_eq(w.projectile_count, 0)
	assert_eq(w.enemy_hp[0], 30.0)
	assert_eq(w.shots_fired, 1)


func test_fires_at_enemy_ahead_while_another_has_walked_past() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.spawn_z": -8.0})
	# The first enemy appears at x=0 while the squad steps 3 m aside, and walks past unshot.
	w.step(SimTestKit.input(3.0, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_z[0] >= 1.0)
	assert_eq(w.shots_fired, 0)
	# Back in the lane column the first enemy left through; a second one comes down it.
	w.step(SimTestKit.input(-3.0, 0, true))
	w.step(SimTestKit.input(0.0, 1, true))
	SimTestKit.run(w, 2, SimTestKit.input(0.0, 0, true))
	assert_eq(w.enemy_count, 2)
	assert_eq(w.shots_fired, 1)


func test_rear_row_fires_at_enemy_between_the_rows_while_another_is_behind_it() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.damage": 0,
				"battle.squad.start_soldiers": 2,
				"battle.squad.formation_max_width_ratio": 0.05,
				"battle.squad.formation_spacing": 3.0,
				"battle.stress.soldiers": 2,
				"battle.arena.spawn_z": -8.0,
			}
		)
	)
	# Soldiers at z=0 and z=3. Two enemies appear at x=0 about 1 m apart; the squad waits 3 m
	# aside until the first is behind the rear soldier and the second is between the rows.
	w.step(SimTestKit.input(3.0, 1))
	SimTestKit.run(w, 30)
	w.step(SimTestKit.input(-3.0, 0, true))
	w.step(SimTestKit.input(3.0, 1, true))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_z[0] >= 3.5)
	assert_between(w.enemy_z[1], 0.5, 2.9)
	var shots_before := w.shots_fired
	w.step(SimTestKit.input(-3.0, 0, true))
	SimTestKit.run(w, 2, SimTestKit.input(0.0, 0, true))
	# Only the rear soldier has an enemy in front of it.
	assert_eq(w.shots_fired - shots_before, 1)


func test_last_step_of_flight_only_reaches_the_remaining_range() -> void:
	var s := SimState.new(RunConfig.new(1, RunConfig.Mode.BATTLE, 0), SimTestKit.registry())
	# 0.1 m of range left at 30 m/s (0.5 m per step). The enemy's edge is 0.2 m past the end of
	# the range, but inside a full step.
	s.projectiles.add(0, 0.0, 0.0, 30.0, 0.1, 10.0, 0.1)
	s.enemies.add(0, 0.0, -0.7, 30.0)
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	ProjectileSim.run(s)
	assert_eq(s.enemies.hp[0], 30.0, "enemy beyond the range must not be hit")
	assert_eq(s.projectiles.count, 0, "projectile expires at the end of its range")
