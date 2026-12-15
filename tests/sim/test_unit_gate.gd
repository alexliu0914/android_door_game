extends GutTest
## Unit gates (P3-1, GAME_DESIGN 5.2, ARCHITECTURE.md 4.10): "+N SCATTER" adds N soldiers of the
## gate's unit; the generator sizes N from the gate's value and the unit's DPS.

const UNIT := GateEffect.Kind.UNIT
const SCATTER := 3
const ENABLED := {"gates.effects.unit.weight": 5.0, "gates.growth.chance": 0.0}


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


func test_the_generator_makes_unit_gates_of_an_allowed_unit() -> void:
	var w := SimTestKit.world(ENABLED, RunConfig.Mode.BATTLE, 3, 59)
	var st := SimTestKit.state(w)
	var seen := 0
	for k in 200:
		GateRowSim.spawn_row(st)
		var g := st.gates
		for i in g.count:
			if g.effect[i] == UNIT:
				seen += 1
				assert_eq(g.unit[i], SCATTER)
				assert_gte(g.value(i), 1.0)
				assert_eq(g.value(i), roundf(g.value(i)), "whole soldiers")
			else:
				assert_eq(g.unit[i], -1, "only unit gates name a unit")
		while g.count > 0:
			g.remove(g.count - 1)
	assert_gt(seen, 0)


func test_a_unit_gate_is_worth_its_budget_in_dps() -> void:
	# 60 rifles (20 DPS each, 1200) and scatter DPS 20: v x 1200 / 20 soldiers.
	var w := SimTestKit.world(ENABLED, RunConfig.Mode.BATTLE, 5, 59)
	var st := SimTestKit.state(w)
	var budget := GateRowSim.row_budget(st.registry.gates, 0.0)
	for k in 200:
		GateRowSim.spawn_row(st)
		var g := st.gates
		for i in g.count:
			if g.effect[i] == UNIT and not g.is_growth(i):
				var v := g.value(i) * 20.0 / 1200.0
				assert_between(v, budget * 0.6 - 0.02, budget * 1.3 + 0.02)
		while g.count > 0:
			g.remove(g.count - 1)


func test_unit_gates_can_grow() -> void:
	var o := ENABLED.duplicate()
	o["gates.growth.chance"] = 1.0
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 9, 59)
	var st := SimTestKit.state(w)
	var grown := 0
	for k in 300:
		GateRowSim.spawn_row(st)
		var g := st.gates
		for i in g.count:
			if g.effect[i] == UNIT and g.is_growth(i):
				grown += 1
				assert_gte(g.base[i], 1.0, "a unit ladder starts at one soldier or more")
		while g.count > 0:
			g.remove(g.count - 1)
	assert_gt(grown, 0)


func test_unit_gates_list_known_units() -> void:
	var docs := SimTestKit.docs()
	docs["gates"]["effects"]["unit"]["units"] = ["dragon"]
	var reg := DataRegistry.from_dicts(docs)
	assert_false(reg.is_valid())
	assert_has(reg.errors, "gates.json: effects.unit.units[0]: no such id in units.json")
