extends GutTest
## WeaponSim: soldiers fire straight ahead whenever their cooldown is up, enemy or not (D19).
## Test squad: one rifle (range 10, 2 shots/s) at x=0, z=0; enemies walk 2 m/s from z=-30.


func test_fires_at_once_without_waiting_for_an_enemy() -> void:
	var w := SimTestKit.world()
	w.step(SimTestKit.input())
	assert_eq(w.enemy_count, 0)
	assert_eq(w.shots_fired, 1)
	assert_eq(w.projectile_count, 1)


func test_fire_rate_matches_unit_definition() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.spawn_z": -8.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	# 2 shots/s for 3 s, first shot at once: 6 or 7 depending on where the 3 s boundary lands.
	assert_between(w.shots_fired, 6, 7)


func test_keeps_firing_with_no_enemy_on_the_field() -> void:
	# D19: an empty lane is no reason to stop; growth gates need the bullets.
	var w := SimTestKit.world()
	SimTestKit.run(w, SimTestKit.seconds(5.0))
	assert_eq(w.enemy_count, 0)
	# 2 shots/s for 5 s, first shot at once.
	assert_between(w.shots_fired, 10, 11)


func test_fires_whatever_column_the_enemies_are_in() -> void:
	var w := SimTestKit.world({"battle.arena.spawn_z": -8.0})
	# The enemy appears at x=0 and the squad steps 3 m aside: the bullets fly past it.
	w.step(SimTestKit.input(3.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_almost_eq(w.enemy_x[0], 0.0, 0.001)
	assert_gt(w.shots_fired, 3)
	assert_eq(w.enemy_hp[0], 30.0, "bullets only fly straight ahead")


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


func test_every_row_fires_not_only_the_front_one() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"battle.squad.start_soldiers": 2,
				"battle.squad.formation_max_width_ratio": 0.05,
				"battle.squad.formation_spacing": 3.0,
				"battle.stress.soldiers": 2,
			}
		)
	)
	w.step(SimTestKit.input())
	assert_eq(w.shots_fired, 2)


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
