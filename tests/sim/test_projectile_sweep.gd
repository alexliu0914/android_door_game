extends GutTest
## Hit tests use the enemy's whole step (prev_z to pos_z) against the projectile's whole step
## (ARCHITECTURE.md 4.4), so a fast small enemy cannot slip past a bullet moving the other way.
## Built straight on SimState, with the enemy's previous position set by hand.


## Enemy radius 0.05 at 30 m/s on a 20 m/s scroll, projectile radius 0.01 at 30 m/s. One step
## moves the enemy 0.833 m and the projectile 0.5 m.
func _arena() -> SimState:
	var o := {
		"enemies.enemies.0.radius": 0.05,
		"enemies.enemies.0.speed": 30.0,
		"battle.arena.scroll_speed": 20.0,
		"gates.growth.hp_per_step": 20.0,
	}
	return SimState.new(RunConfig.new(1, RunConfig.Mode.BATTLE, 0), SimTestKit.registry(o))


func _bullet(s: SimState) -> void:
	s.projectiles.add(0, 0.0, -5.0, 30.0, 0.01, 10.0, 10.0)


## An enemy that stood at z_prev and now stands at z_now.
func _enemy(s: SimState, z_prev: float, z_now: float) -> int:
	var j := s.enemies.add(0, 0.0, z_now, 1000.0)
	s.enemies.prev_z[j] = z_prev
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	return j


func test_a_fast_small_enemy_cannot_cross_a_bullet_between_two_steps() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -5.7, -4.867)
	ProjectileSim.run(s)
	assert_eq(s.enemies.hp[j], 990.0, "the paths cross, so the bullet hits")
	assert_eq(s.projectiles.count, 0)


func test_an_enemy_that_stays_behind_the_bullet_is_not_hit() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -4.0, -3.2)
	ProjectileSim.run(s)
	assert_eq(s.enemies.hp[j], 1000.0)
	assert_eq(s.projectiles.count, 1)


func test_an_enemy_that_is_still_out_of_reach_is_not_hit() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -7.0, -6.167)
	ProjectileSim.run(s)
	assert_eq(s.enemies.hp[j], 1000.0, "ends the step 0.67 m short of the bullet's end")


func test_the_enemy_the_bullet_meets_first_takes_the_hit() -> void:
	var s := _arena()
	_bullet(s)
	var near := _enemy(s, -5.7, -4.867)
	var far := _enemy(s, -6.0, -5.167)
	ProjectileSim.run(s)
	assert_eq(s.enemies.hp[near], 990.0)
	assert_eq(s.enemies.hp[far], 1000.0)


func _gate(s: SimState, z: float) -> void:
	s.gates.add(0, GateEffect.Kind.COUNT, -4.5, 4.5, z, PackedFloat32Array([-2, 0, 2, 4, 6]))


func test_a_gate_met_before_the_moving_enemy_eats_the_bullet() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -5.7, -4.867)
	# Gate top at -5.1, the bullet meets the enemy only at about -5.24.
	_gate(s, -5.4)
	ProjectileSim.run(s)
	assert_eq(s.gates.damage[0], 10.0)
	assert_eq(s.enemies.hp[j], 1000.0)


func test_an_enemy_met_before_the_gate_takes_the_bullet() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -5.7, -4.867)
	# Gate top at -5.3, behind the enemy's contact point at about -5.24.
	_gate(s, -5.6)
	ProjectileSim.run(s)
	assert_eq(s.gates.damage[0], 0.0)
	assert_eq(s.enemies.hp[j], 990.0)


func test_a_stopped_enemy_is_met_where_its_edge_is() -> void:
	var s := _arena()
	_bullet(s)
	var j := _enemy(s, -5.3, -5.3)
	_gate(s, -5.6)
	ProjectileSim.run(s)
	# Edge at -5.3 + 0.06 = -5.24 is above the gate's top at -5.3.
	assert_eq(s.enemies.hp[j], 990.0)
	assert_eq(s.gates.damage[0], 0.0)
