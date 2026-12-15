extends GutTest
## Passing a gate row (ARCHITECTURE.md 4.9, GAME_DESIGN 5): which gate the squad takes, one gate
## per row, and what each effect does to the army. Gates are placed by hand at z = 0 so they are
## passed on the next step. Test rifle is unit 0 (the squad unit).

const COUNT := GateEffect.Kind.COUNT
const MULT := GateEffect.Kind.MULTIPLY
const ATK := GateEffect.Kind.ATK
const SPD := GateEffect.Kind.SPD
const RANGE := GateEffect.Kind.RANGE
const LEFT := Vector2(-4.5, -1.5)
const MIDDLE := Vector2(-1.5, 1.5)
const RIGHT := Vector2(1.5, 4.5)


func _row_of_three(w: SimWorld, z: float, row: int = 0) -> void:
	SimTestKit.put_gate(w, COUNT, 2.0, z, LEFT, row)
	SimTestKit.put_gate(w, COUNT, 5.0, z, MIDDLE, row)
	SimTestKit.put_gate(w, COUNT, 9.0, z, RIGHT, row)


func _passed(w: SimWorld) -> SimEventBuffer:
	return SimTestKit.drain(w)


func test_the_gate_with_the_largest_overlap_is_taken() -> void:
	for case: Array in [[-3.0, 2], [0.0, 5], [3.0, 9]]:
		var w := SimTestKit.world()
		_row_of_three(w, 0.0)
		SimTestKit.state(w).squad_x = case[0]
		w.step(SimTestKit.input())
		assert_eq(w.soldier_total, 1 + int(case[1]), "squad at %s" % case[0])


func test_a_squad_on_the_border_takes_the_gate_it_overlaps_more() -> void:
	# A 5 soldier squad is about 1.9 m wide; centred at 1.2 it overlaps the middle gate 1.45 m
	# (-1.5 to 1.5) and the right gate 0.5 m... so the middle one.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 4)
	_row_of_three(w, 0.0)
	var st := SimTestKit.state(w)
	st.squad_x = 1.2
	var extent := st.formation_extent
	assert_gt(extent, 0.5)
	w.step(SimTestKit.input())
	var left_overlap := 1.5 - (1.2 - extent)
	var right_overlap := (1.2 + extent) - 1.5
	var expected := 5 if left_overlap > right_overlap else 9
	assert_eq(w.soldier_total, 5 + expected)


func test_an_exact_tie_goes_to_the_gate_containing_the_centre_then_the_left_one() -> void:
	var w := SimTestKit.world()
	SimTestKit.put_gate(w, COUNT, 4.0, 0.0, Vector2(-4.5, 0.0))
	SimTestKit.put_gate(w, COUNT, 8.0, 0.0, Vector2(0.0, 4.5))
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 1 + 4, "centre on the border lies in both, so the left one")
	# A tie that only one gate wins by containing the centre: the squad is zero width.
	var w2 := SimTestKit.world()
	SimTestKit.put_gate(w2, COUNT, 4.0, 0.0, Vector2(-4.5, 0.5))
	SimTestKit.put_gate(w2, COUNT, 8.0, 0.0, Vector2(0.5, 4.5))
	SimTestKit.state(w2).squad_x = 1.0
	SimTestKit.state(w2).soldiers.count = 0
	SimTestKit.state(w2).formation_extent = 0.0
	w2.step(SimTestKit.input())
	assert_eq(ArmyOps.total_soldiers(SimTestKit.state(w2)), 8)


func test_one_row_gives_one_gate_and_is_removed() -> void:
	var w := SimTestKit.world()
	_row_of_three(w, 0.0, 0)
	_row_of_three(w, -10.0, 1)
	w.step(SimTestKit.input())
	var events := _passed(w)
	assert_eq(events.count_of(SimEventBuffer.Kind.GATE_PASSED), 1)
	assert_eq(w.gate_count, 3, "only the row that arrived is gone")
	assert_eq(w.gate_z, PackedFloat32Array([-10.0, -10.0, -10.0]))


func test_the_event_reports_centre_effect_and_applied_value() -> void:
	var w := SimTestKit.world()
	SimTestKit.put_gate(w, ATK, 0.25, 0.0, MIDDLE)
	w.step(SimTestKit.input())
	var events := _passed(w)
	var k := 0
	while events.kind[k] != SimEventBuffer.Kind.GATE_PASSED:
		k += 1
	assert_almost_eq(events.x[k], 0.0, 1e-5)
	assert_almost_eq(events.value[k], 0.25, 1e-5)
	assert_eq(events.ival[k], ATK)


func test_gates_scroll_and_a_row_passes_when_it_reaches_the_front() -> void:
	var w := SimTestKit.world({"battle.arena.scroll_speed": 6.0})
	SimTestKit.put_gate(w, COUNT, 3.0, -0.35)
	w.step(SimTestKit.input())
	assert_almost_eq(w.gate_z[0], -0.25, 1e-5)
	assert_almost_eq(w.gate_prev_z[0], -0.35, 1e-5)
	SimTestKit.run(w, 2)
	assert_eq(w.soldier_total, 1, "z is -0.05, not yet")
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 4)
	assert_eq(w.gate_count, 0)


func test_count_gates_add_and_remove_soldiers() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 9)
	SimTestKit.put_gate(w, COUNT, 6.0, 0.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 16)
	SimTestKit.put_gate(w, COUNT, -4.0, 0.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 12)


func test_a_negative_gate_larger_than_the_army_ends_the_run() -> void:
	var w := SimTestKit.world()
	SimTestKit.put_gate(w, COUNT, -5.0, 0.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 0)
	assert_eq(w.phase, SimWorld.Phase.LOST)


func test_a_multiply_gate_multiplies_the_army() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 9)
	SimTestKit.put_gate(w, MULT, 1.5)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 15)


func test_a_multiply_gate_survives_float32_storage_of_its_factor() -> void:
	# The ladder is float32: x1.3 is stored as 1.2999999523, and 30 x that floors to 38.
	# The fixture starts with 1 soldier, so 29 extra make 30.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 29)
	SimTestKit.put_gate(w, MULT, 1.3)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 39)
	var w2 := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 44)
	SimTestKit.put_gate(w2, MULT, 1.4)
	w2.step(SimTestKit.input())
	assert_eq(w2.soldier_total, 63)


func test_a_count_gate_applies_the_number_it_shows_whatever_the_rounding_step() -> void:
	# COUNT is applied as the whole number of soldiers the gate shows ("+1" for 1.4), not snapped
	# to a rounding step. D23 fixed count.round at 1 in the schema, so the case is a fractional value.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 4)
	SimTestKit.put_gate(w, COUNT, 1.4)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 6)


func test_bonus_gates_add_to_the_team_bonuses() -> void:
	var w := SimTestKit.world()
	SimTestKit.put_gate(w, ATK, 0.5, 0.0, Vector2(-4.5, 4.5), 0)
	SimTestKit.put_gate(w, ATK, 0.25, 0.0, Vector2(-4.5, 4.5), 1)
	SimTestKit.put_gate(w, SPD, 0.4, 0.0, Vector2(-4.5, 4.5), 2)
	SimTestKit.put_gate(w, RANGE, 0.2, 0.0, Vector2(-4.5, 4.5), 3)
	w.step(SimTestKit.input())
	assert_almost_eq(w.atk_bonus, 0.75, 1e-5, "additive")
	assert_almost_eq(w.spd_bonus, 0.4, 1e-5)
	assert_almost_eq(w.range_bonus, 0.2, 1e-5)
	assert_eq(w.gate_count, 0)


func test_a_gate_applies_its_current_ladder_level() -> void:
	var w := SimTestKit.world()
	var g := SimTestKit.put_growth_gate(w, COUNT, -3.0, 4.5, 3, 30.0)
	SimTestKit.state(w).gates.level[g] = 2
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 7)


func test_removing_a_row_keeps_the_other_rows_ladders_intact() -> void:
	var w := SimTestKit.world({"battle.arena.scroll_speed": 6.0})
	SimTestKit.put_gate(w, COUNT, 1.0, 0.0, LEFT, 0)
	SimTestKit.put_growth_gate(w, COUNT, 1.0, 1.0, 3, 11.0, -5.0, MIDDLE, 1)
	SimTestKit.put_growth_gate(w, COUNT, 4.0, 1.0, 4, 22.0, -5.0, RIGHT, 1)
	w.step(SimTestKit.input())
	assert_eq(w.gate_count, 2)
	assert_eq(w.gate_levels, PackedInt32Array([4, 3]), "swap-remove moved the last gate")
	var st := SimTestKit.state(w)
	assert_eq(SimTestKit.ladder_of(st.gates, 0), PackedFloat32Array([4.0, 5.0, 6.0, 7.0]))
	assert_eq(st.gates.level_hp[0], 22.0, "the moved gate keeps its own damage per level")
	assert_eq(st.gates.level_hp[1], 11.0)
	assert_eq(w.gate_value, PackedFloat32Array([4.0, 1.0]))
