extends GutTest
## ArmyOps and the reserve (ARCHITECTURE.md 4.9, GAME_DESIGN 4.1): adding, removing and
## multiplying soldiers, refills after deaths, defeat. Test data: rifle (0, the squad unit),
## guard (1) and heavy (2).

const RIFLE := 0
const GUARD := 1
const HEAVY := 2


func _kill(w: SimWorld, index: int) -> void:
	SimTestKit.state(w).soldiers.hp[index] = 0.0
	w.step(SimInput.new())


func _types(w: SimWorld) -> Array:
	return Array(SimTestKit.state(w).soldiers.type_id.slice(0, w.soldier_count))


func test_the_starting_squad_makes_no_arrival_event() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 4)
	assert_eq(w.soldier_count, 5)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.SOLDIERS_ADDED), 0)


func test_added_soldiers_fill_the_field_then_the_reserve() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 297)
	ArmyOps.add_soldiers(SimTestKit.state(w), GUARD, 5)
	assert_eq([w.soldier_count, w.reserve_count, w.soldier_total], [300, 3, 303])
	assert_eq(SimTestKit.state(w).reserve_by_type, PackedInt32Array([0, 3, 0, 0]))


func test_adding_soldiers_reports_one_event_with_the_count_and_type() -> void:
	var w := SimTestKit.world()
	w.step(SimTestKit.input(1.5))
	SimTestKit.drain(w)  # the step's own events (soldiers fire at once, D19)
	ArmyOps.add_soldiers(SimTestKit.state(w), HEAVY, 4)
	var events := SimTestKit.drain(w)
	# One summary event first; SOLDIER_LANDED events (one per newcomer) follow it.
	assert_eq(events.count_of(SimEventBuffer.Kind.SOLDIERS_ADDED), 1)
	assert_eq(events.kind[0], SimEventBuffer.Kind.SOLDIERS_ADDED)
	assert_almost_eq(events.x[0], w.squad_x, 0.0001)
	assert_eq([events.z[0], events.value[0], events.ival[0]], [0.0, 4.0, HEAVY])


func test_the_event_counts_only_the_soldiers_who_land_on_the_field() -> void:
	# The view drops a pillar on each newcomer; soldiers sent to the reserve never appear.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 297)
	ArmyOps.add_soldiers(SimTestKit.state(w), RIFLE, 5)
	var events := SimTestKit.drain(w)
	assert_eq(events.count_of(SimEventBuffer.Kind.SOLDIERS_ADDED), 1)
	assert_eq(events.value[0], 2.0, "2 of 5 fit on the field")
	ArmyOps.add_soldiers(SimTestKit.state(w), RIFLE, 4)
	assert_eq(SimTestKit.drain(w).count, 0, "all went to the reserve: nobody landed")


func test_each_soldier_who_lands_reports_where_it_stands() -> void:
	# The view drops a pillar on each newcomer; guessing "the end of the store" picks old soldiers
	# once a death swap-removes a newcomer before the frame's events are read.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 297)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, RIFLE, 5)
	var events := SimTestKit.drain(w)
	var landed := []
	for k in events.count:
		if events.kind[k] == SimEventBuffer.Kind.SOLDIER_LANDED:
			landed.append(Vector2(events.x[k], events.z[k]))
	assert_eq(landed.size(), 2, "2 of 5 fit on the field")
	for i in range(298, 300):
		assert_has(landed, Vector2(st.soldiers.pos_x[i], st.soldiers.pos_z[i]))


func test_adding_nobody_changes_nothing() -> void:
	var w := SimTestKit.world()
	var before := w.state_hash()
	ArmyOps.add_soldiers(SimTestKit.state(w), RIFLE, 0)
	ArmyOps.add_soldiers(SimTestKit.state(w), RIFLE, -3)
	assert_eq(w.state_hash(), before)
	assert_eq(SimTestKit.drain(w).count, 0)


func test_removal_takes_the_reserve_before_the_field() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 301)
	assert_eq([w.soldier_count, w.reserve_count], [300, 2])
	ArmyOps.remove_soldiers(SimTestKit.state(w), 1)
	assert_eq([w.soldier_count, w.reserve_count], [300, 1])
	ArmyOps.remove_soldiers(SimTestKit.state(w), 3)
	assert_eq([w.soldier_count, w.reserve_count], [298, 0])


func test_removal_takes_the_rearmost_soldiers_whatever_their_type() -> void:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	ArmyOps.add_soldiers(s, GUARD, 8)
	ArmyOps.add_soldiers(s, HEAVY, 8)
	ArmyOps.remove_soldiers(s, 3)
	assert_eq(s.soldiers.count, 13)
	var heavies := 0
	for i in s.soldiers.count:
		heavies += int(s.soldiers.type_id[i] == HEAVY)
	assert_eq(heavies, 5, "guards sit in front; the 3 rearmost heavies go")
	assert_true(s.formation_dirty, "the survivors re-form")


func test_removing_more_than_everyone_empties_the_army() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 301)
	ArmyOps.remove_soldiers(SimTestKit.state(w), 10000)
	assert_eq([w.soldier_count, w.reserve_count], [0, 0])
	w.step(SimInput.new())
	assert_eq(w.phase, SimWorld.Phase.LOST)


func test_multiply_floors_each_type_separately() -> void:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	ArmyOps.add_soldiers(s, RIFLE, 3)
	ArmyOps.add_soldiers(s, GUARD, 5)
	ArmyOps.multiply(s, 1.5)
	var totals := ArmyOps.reserve_by_type_totals(s)
	assert_eq(totals, PackedInt32Array([4, 7, 0, 0]), "floor(4.5), floor(7.5)")


func test_multiply_counts_the_reserve_and_puts_the_extra_there_when_the_field_is_full() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 302)
	assert_eq(w.soldier_total, 303)
	ArmyOps.multiply(SimTestKit.state(w), 1.1)
	assert_eq(w.soldier_total, 333, "floor(303 x 1.1)")
	assert_eq([w.soldier_count, w.reserve_count], [300, 33])


func test_multiply_is_not_fooled_by_float_error() -> void:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	ArmyOps.add_soldiers(s, RIFLE, 45)
	ArmyOps.multiply(s, 1.4)
	assert_eq(ArmyOps.total_soldiers(s), 63, "45 x 1.4 is 63, but the float is 62.99999999999999")


func test_multiply_by_one_changes_nothing() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 6)
	var before := w.state_hash()
	ArmyOps.multiply(SimTestKit.state(w), 1.0)
	assert_eq(w.state_hash(), before)
	assert_eq(SimTestKit.drain(w).count, 0)


func test_a_dead_soldier_is_replaced_from_the_reserve_in_place() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 2)
	var s := SimTestKit.state(w)
	s.reserve_by_type[RIFLE] = 2
	s.reserve_by_type[GUARD] = 1
	var x := w.soldier_x[0]
	var z := w.soldier_z[0]
	s.soldiers.hp[0] = 1.0
	_kill(w, 0)
	assert_eq([w.soldier_count, s.reserve_by_type[RIFLE], s.reserve_by_type[GUARD]], [3, 1, 1])
	assert_eq(w.soldier_hp[0], 100.0, "the newcomer is at full health")
	assert_eq([w.soldier_x[0], w.soldier_z[0]], [x, z], "same type: nobody has to move")
	assert_false(s.formation_dirty)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.SOLDIER_KILLED), 1)


func test_without_a_same_type_reserve_the_squad_unit_steps_in() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 2)
	var s := SimTestKit.state(w)
	s.soldiers.type_id[0] = GUARD
	s.reserve_by_type[RIFLE] = 1
	s.reserve_by_type[HEAVY] = 1
	_kill(w, 0)
	assert_eq(w.soldier_count, 3)
	assert_eq(
		s.reserve_by_type, PackedInt32Array([0, 0, 1, 0]), "the rifle was used, not the heavy"
	)
	assert_eq(_types(w).count(GUARD), 0)
	assert_eq(_types(w).count(RIFLE), 3)


func test_with_only_other_types_left_in_the_reserve_one_still_steps_in() -> void:
	# Otherwise the field could sit empty while the reserve is not, and the run would never end.
	var w := SimTestKit.world()
	var s := SimTestKit.state(w)
	s.reserve_by_type[HEAVY] = 1
	_kill(w, 0)
	assert_eq(w.soldier_count, 1)
	assert_eq(_types(w), [HEAVY])
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_an_empty_reserve_leaves_a_gap_and_the_formation_closes_it() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 5)
	_kill(w, 2)
	assert_eq(w.soldier_count, 5)
	assert_true(SimTestKit.state(w).formation_dirty)
	w.step(SimInput.new())
	assert_false(SimTestKit.state(w).formation_dirty)


func test_the_run_is_lost_only_when_field_and_reserve_are_both_empty() -> void:
	var w := SimTestKit.world()
	SimTestKit.state(w).reserve_by_type[RIFLE] = 1
	_kill(w, 0)
	assert_eq([w.soldier_count, w.reserve_count], [1, 0])
	assert_eq(w.phase, SimWorld.Phase.RUNNING)
	_kill(w, 0)
	assert_eq(w.soldier_count, 0)
	assert_eq(w.phase, SimWorld.Phase.LOST)


func test_a_mixed_army_gets_a_multiplier_that_adds_a_soldier() -> void:
	# PR #3 review: 3 riflemen and 3 scatter gunners total 6, and 7 / 6 rounds up to x1.2, but
	# ArmyOps.multiply floors each type on its own: 3 x 1.2 = 3.6 -> 3 for both, nobody joins.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 2)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, 3, 3)
	var army := GateRowSim.army_figures(st)
	var m := GateValues.min_multiply(st.registry.gates, army)
	var before := ArmyOps.total_soldiers(st)
	ArmyOps.multiply(st, m)
	assert_gt(ArmyOps.total_soldiers(st), before, "x%s must add someone" % m)
	assert_almost_eq(m, 1.4, 1e-5, "the smallest step that does: 3 x 1.4 = 4.2")
