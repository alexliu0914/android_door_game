extends GutTest
## The dense round formation and the squeeze at the lane edge (P3-15, D22, ARCHITECTURE.md
## 4.11): soldiers fill a hexagonal disk outward from its centre, its front on z = 0, row_priority
## from front to back; pushed against a wall the squad may go further and its outer soldiers
## crowd inwards instead of leaving the lane. Test data with shape "circle", spacing 0.5.

const RIFLE := 0
const GUARD := 1
const CIRCLE := {"battle.squad.shape": "circle", "battle.squad.squeeze_ratio": 0.5}


func _world(soldiers: int) -> SimWorld:
	return SimTestKit.world(CIRCLE, RunConfig.Mode.BATTLE, 1, soldiers - 1)


func _span(values: PackedFloat32Array) -> float:
	var a := Array(values)
	return a.max() - a.min()


func test_a_round_formation_is_about_as_deep_as_it_is_wide() -> void:
	for n in [7, 19, 60, 150]:
		var w := _world(n)
		var width := _span(w.soldier_x)
		var depth := _span(w.soldier_z)
		assert_almost_eq(depth / width, 1.0, 0.25, "%d soldiers" % n)
		assert_almost_eq(Array(w.soldier_z).min(), 0.0, 1e-4, "the front on z = 0")


func test_seven_soldiers_make_a_hexagon_around_one() -> void:
	var w := _world(7)
	var at_centre := 0
	for i in 7:
		var d := Vector2(w.soldier_x[i], w.soldier_z[i]).distance_to(Vector2(0.0, 0.433))
		if d < 0.01:
			at_centre += 1
		else:
			assert_almost_eq(d, 0.5, 0.01, "six around the centre, one spacing away")
	assert_eq(at_centre, 1)


func test_the_formation_grows_outward() -> void:
	var small := _span(_world(20).soldier_x)
	var big := _span(_world(200).soldier_x)
	assert_gt(big, small * 2.5, "ten times the soldiers, about three times as wide")


func test_no_two_soldiers_share_a_slot() -> void:
	var w := _world(137)
	var seen := {}
	for i in w.soldier_count:
		var key := Vector2(snappedf(w.soldier_x[i], 0.001), snappedf(w.soldier_z[i], 0.001))
		assert_false(seen.has(key), "slot %s used twice" % key)
		seen[key] = true


func test_row_priority_still_runs_front_to_back() -> void:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry(CIRCLE))
	ArmyOps.add_soldiers(s, RIFLE, 20)
	ArmyOps.add_soldiers(s, GUARD, 10)
	var guard_back := -INF
	var rifle_front := INF
	for i in s.soldiers.count:
		if s.soldiers.type_id[i] == GUARD:
			guard_back = maxf(guard_back, s.soldiers.slot_z[i])
		else:
			rifle_front = minf(rifle_front, s.soldiers.slot_z[i])
	assert_lte(guard_back, rifle_front, "guards (priority 1) in front of rifles (3)")


func test_pushed_to_the_wall_the_squad_goes_further_and_squeezes() -> void:
	var w := _world(60)
	var st := SimTestKit.state(w)
	var push := SimTestKit.input(100.0)
	SimTestKit.run(w, 60, push)
	var half := st.half_lane()
	assert_almost_eq(w.squad_x, half - st.formation_extent * 0.5, 1e-4, "squeeze_ratio 0.5")
	var against_wall := 0
	for i in w.soldier_count:
		var edge := w.soldier_x[i] + st.unit_radius[RIFLE]
		assert_lte(edge, half + 1e-4, "nobody leaves the lane")
		if edge > half - 1e-4:
			against_wall += 1
	assert_gt(against_wall, 3, "the outer soldiers crowd against the wall")


func test_without_squeeze_the_whole_formation_stays_clear_of_the_wall() -> void:
	var w := SimTestKit.world(
		{"battle.squad.shape": "circle", "battle.squad.squeeze_ratio": 0.0},
		RunConfig.Mode.BATTLE,
		1,
		59
	)
	var st := SimTestKit.state(w)
	SimTestKit.run(w, 60, SimTestKit.input(100.0))
	assert_almost_eq(w.squad_x, st.half_lane() - st.formation_extent, 1e-4)


func test_a_squeezed_squad_takes_the_gate_at_the_wall() -> void:
	# Three 3 m gates; 150 soldiers are wider than one, the squad pushed right takes the right one.
	var w := _world(150)
	SimTestKit.run(w, 60, SimTestKit.input(100.0))
	for k in 3:
		SimTestKit.put_gate(
			w, GateEffect.Kind.COUNT, k + 1.0, 0.0, Vector2(-4.5 + 3 * k, -1.5 + 3 * k)
		)
	assert_eq(SimTestKit.state(w).gates.value(GateSim.pick(SimTestKit.state(w), 0)), 3.0)
