extends GutTest
## Multi-shot units with a spread (P3-1, ARCHITECTURE.md 4.10): a volley fans out evenly over
## spread_deg, pellets keep their direction when they merge, and the fan reaches enemies beside
## the squad's line. Test scatter: 4 damage x 5 pellets over 30 degrees, range 6 m, 20 m/s.

const RIFLE := 0
const SCATTER := 3


func _state(shooters: Array, threshold: int = 3) -> SimState:
	var o := {"battle.volley.merge_threshold": threshold}
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry(o))
	for x: float in shooters:
		s.soldiers.add(SCATTER, x, 0.0, x, 0.0, 150.0)
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	return s


func _sorted_drifts(s: SimState) -> Array:
	var out := []
	for i in s.projectiles.count:
		out.append(s.projectiles.drift[i])
	out.sort()
	return out


func test_a_volley_fans_out_evenly_over_the_spread() -> void:
	var s := _state([0.0])
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 5)
	var expected := []
	for deg: float in [-15.0, -7.5, 0.0, 7.5, 15.0]:
		expected.append(tan(deg_to_rad(deg)))
	var drifts := _sorted_drifts(s)
	for k in 5:
		assert_almost_eq(drifts[k], expected[k], 1e-5)
	assert_eq(s.shots_fired, 5)


func test_pellets_drift_sideways_as_they_fly() -> void:
	var w := SimTestKit.world({"battle.squad.unit": "scatter"})
	SimTestKit.run(w, 6)
	# 6 steps: fired on the first, moved on each, so 6 x 20 / 60 = 2 m along -z.
	var xs := Array(w.projectile_x)
	xs.sort()
	assert_eq(xs.size(), 5)
	var travelled := -w.projectile_z[0]
	assert_almost_eq(xs[4], tan(deg_to_rad(15.0)) * travelled, 1e-3)
	assert_almost_eq(xs[0], -xs[4], 1e-4, "symmetric")
	assert_almost_eq(xs[2], 0.0, 1e-5, "the middle pellet flies straight")


func _hits_beside(unit: String) -> float:
	# A stationary enemy 1 m to the side and 4 m ahead: a straight shot passes 1 m wide of it;
	# the outer pellet is ~1.07 m out at that depth, within the 0.4 m reach.
	var w := (
		SimTestKit
		. world(
			{
				"battle.squad.unit": unit,
				"enemies.enemies.0.speed": 0.0,
				"enemies.enemies.0.hp": 1000.0,
				"levels.levels.0.waves.spread": 0.0,
			}
		)
	)
	var st := SimTestKit.state(w)
	st.enemies.add(0, 1.0, -4.0, 1000.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	return 1000.0 - w.enemy_hp[0]


func test_the_fan_reaches_an_enemy_beside_the_line_of_fire() -> void:
	assert_gt(_hits_beside("scatter"), 0.0)
	assert_eq(_hits_beside("rifle"), 0.0, "a straight shot misses")


func test_merged_pellets_keep_their_direction() -> void:
	var s := _state([0.0, 0.05, 0.1, 0.15], 1)
	WeaponSim.run(s)
	var p := s.projectiles
	assert_eq(p.count, 5, "one bullet per pellet direction")
	for i in p.count:
		assert_eq(p.visual_count[i], 4)
		assert_almost_eq(p.damage[i], 16.0, 1e-4)
	assert_eq(_sorted_drifts(s).size(), 5)


func test_a_full_store_holds_a_fan_that_cannot_fit() -> void:
	var s := _state([0.0])
	for k in ProjectileStore.CAPACITY - 2:
		s.projectiles.add(RIFLE, 4.0, 0.0, 20.0, 0.1, 1.0, 10.0)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, ProjectileStore.CAPACITY - 2, "no partial fan")
	assert_eq(s.projectile_overflow, 1)
	assert_eq(s.shots_fired, 0)


func test_a_drift_moves_with_its_projectile_on_remove() -> void:
	var p := ProjectileStore.new()
	p.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	var last := p.add(0, 1.0, 0.0, 20.0, 0.1, 10.0, 10.0, 0.25)
	assert_eq(p.drift[last], 0.25)
	p.remove(0)
	assert_eq(p.drift[0], 0.25)


func test_shotguns_stand_in_front_of_assault_in_the_real_data() -> void:
	var reg := DataRegistry.load_dir()
	var s := SimState.new(RunConfig.new(1), reg)
	ArmyOps.add_soldiers(s, reg.unit_index("assault"), 12)
	ArmyOps.add_soldiers(s, reg.unit_index("shotgun"), 6)
	var shotgun_back := -INF
	var assault_front := INF
	for i in s.soldiers.count:
		if s.soldiers.type_id[i] == reg.unit_index("shotgun"):
			shotgun_back = maxf(shotgun_back, s.soldiers.slot_z[i])
		else:
			assault_front = minf(assault_front, s.soldiers.slot_z[i])
	assert_lte(shotgun_back, assault_front, "row_priority 2 before 3")
