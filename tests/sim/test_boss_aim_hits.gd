extends GutTest
## Slanted bullets against the boss (P4-A3, ARCHITECTURE.md 4.16): the boss is hit where a bullet's
## whole step, a slanted segment, crosses its rectangle, not where the step's starting x lies.
## Test boss: 2 x 1 m, so at z -10 it spans x -1..1 and z -10.5..-9.5. Test rifle: 20 m/s, so a
## step is 1/3 m along -z.

const RIFLE := 0


func _state() -> SimState:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	s.boss_active = true
	s.boss_hp = 1000.0
	s.boss_max_hp = 1000.0
	s.boss_x = 0.0
	s.boss_z = -10.0
	return s


func _shoot(s: SimState, x: float, z: float, drift: float) -> void:
	s.projectiles.add(RIFLE, x, z, 20.0, 0.1, 10.0, 30.0, drift)


func _fly(s: SimState, steps: int) -> void:
	for k in steps:
		ProjectileSim.run(s)


func test_a_bullet_leaving_the_boss_sideways_misses_it() -> void:
	# Starts inside the boss's x span but is at x 1.05 by the boss's front and further out after.
	var s := _state()
	_shoot(s, 0.95, -9.4, 1.0)
	_fly(s, 6)
	assert_eq(s.boss_hp, 1000.0)


func test_a_bullet_entering_from_the_side_hits_where_it_crosses_the_front() -> void:
	var s := _state()
	_shoot(s, 1.05, -9.4, -1.0)
	ProjectileSim.run(s)
	assert_eq(s.boss_hp, 990.0, "hit in the step it crosses the front")
	var i := s.events.kind.find(SimEventBuffer.Kind.OBJECT_HIT)
	assert_almost_eq(s.events.z[i], -9.5, 1e-4, "at the front")
	assert_almost_eq(s.events.x[i], 0.95, 1e-4, "where the path is at the front")


func test_a_bullet_crossing_a_corner_within_one_step_hits() -> void:
	# x 1.2 at the front, 0.866 by the step's end: inside for the last part of the step only.
	var s := _state()
	_shoot(s, 1.2, -9.5, -1.0)
	ProjectileSim.run(s)
	assert_eq(s.boss_hp, 990.0)
	var i := s.events.kind.find(SimEventBuffer.Kind.OBJECT_HIT)
	assert_almost_eq(s.events.x[i], 1.0, 1e-4, "enters through the side")
	assert_almost_eq(s.events.z[i], -9.7, 1e-4)


func test_a_straight_bullet_is_tested_as_before() -> void:
	var s := _state()
	_shoot(s, 0.95, -9.4, 0.0)
	_shoot(s, 1.05, -9.4, 0.0)
	_fly(s, 6)
	assert_eq(s.boss_hp, 990.0, "only the one inside the span")


func test_a_slanted_bullet_aimed_at_the_boss_from_the_side_hits_it() -> void:
	var s := _state()
	s.soldiers.add(RIFLE, -3.0, 0.0, -3.0, 0.0, 100.0)
	var o := {"battle.boss_aim.max_deg": 20.0}
	var aimed := SimState.new(RunConfig.new(1), SimTestKit.registry(o))
	aimed.enemy_grid.rebuild(aimed.enemies.pos_x, aimed.enemies.pos_z, aimed.enemies.count)
	aimed.soldiers.add(RIFLE, -3.0, 0.0, -3.0, 0.0, 100.0)
	for t: SimState in [s, aimed]:
		t.boss_active = true
		t.boss_hp = 1000.0
		t.boss_x = 0.0
		t.boss_z = -10.0
		WeaponSim.run(t)
		_fly(t, 40)
	assert_eq(s.boss_hp, 1000.0, "straight from 3 m aside misses")
	assert_eq(aimed.boss_hp, 990.0, "aimed hits")
