extends GutTest
## Unit gates (P3-1, GAME_DESIGN 5.2, ARCHITECTURE.md 4.10): "+N SCATTER" adds N soldiers of the
## gate's unit; the generator sizes N from the gate's value and the unit's DPS.

const UNIT := GateEffect.Kind.UNIT
const SCATTER := 3
const PLAIN := [{"weight": 1, "gates": [{"effect": "unit", "unit": "scatter", "start": 0.3}]}]
const GROWING := [
	{"weight": 1, "gates": [{"effect": "unit", "unit": "scatter", "start": 0.1, "top": 0.5}]}
]


func test_passing_a_unit_gate_adds_soldiers_of_its_unit() -> void:
	var w := SimTestKit.world()
	SimTestKit.put_gate(w, UNIT, 4.0, 0.0, Vector2(-4.5, 4.5), 0, SCATTER)
	var ev := SimTestKit.drain(w)
	w.step(SimTestKit.input())
	ev = SimTestKit.drain(w)
	var st := SimTestKit.state(w)
	assert_eq(ArmyOps.reserve_by_type_totals(st)[SCATTER], 4)
	assert_eq(w.soldier_total, 5)
	assert_eq(ev.count_of(SimEventBuffer.Kind.GATE_PASSED), 1)


func test_unit_gate_soldiers_beyond_the_field_cap_wait_in_the_reserve() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, SoldierStore.CAPACITY - 3)
	SimTestKit.put_gate(w, UNIT, 5.0, 0.0, Vector2(-4.5, 4.5), 0, SCATTER)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_count, SoldierStore.CAPACITY)
	assert_eq(SimTestKit.state(w).reserve_by_type[SCATTER], 3)


func _row(templates: Array, soldiers: int) -> SimState:
	var w := SimTestKit.world(
		{"gates.templates": templates}, RunConfig.Mode.BATTLE, 3, soldiers - 1
	)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	return st


func test_the_generator_makes_a_unit_gate_of_its_templates_unit() -> void:
	# 60 soldiers, 0.3 N = 18 basic soldiers' worth; scatter costs 2, so 9 of them.
	var st := _row(PLAIN, 60)
	assert_eq(st.gates.effect[0], UNIT)
	assert_eq(st.gates.unit[0], SCATTER)
	assert_eq(st.gates.value(0), 9.0)


func test_a_unit_gate_gives_at_least_one_soldier() -> void:
	var st := _row(
		[{"weight": 1, "gates": [{"effect": "unit", "unit": "scatter", "start": 0.01}]}], 1
	)
	assert_eq(st.gates.value(0), 1.0)


func test_unit_gates_can_grow() -> void:
	# 60 soldiers: 0.1 N / 2 = 3 up to 0.5 N / 2 = 15.
	var st := _row(GROWING, 60)
	assert_true(st.gates.is_growth(0))
	assert_eq(SimTestKit.ladder_of(st.gates, 0)[0], 3.0)
	assert_eq(st.gates.base[0] + (st.gates.levels[0] - 1) * st.gates.step[0], 15.0)


func test_unit_gates_list_known_units() -> void:
	var docs := SimTestKit.docs()
	docs["gates"]["templates"] = [
		{"weight": 1, "gates": [{"effect": "unit", "unit": "dragon", "start": 0.3}]}
	]
	var reg := DataRegistry.from_dicts(docs)
	assert_false(reg.is_valid())
	assert_has(reg.errors, "gates.json: templates[0].gates[0].unit: no such id in units.json")
