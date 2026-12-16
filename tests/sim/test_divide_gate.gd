extends GutTest
## Divide gates (P3-10, D21, ARCHITECTURE.md 4.10): "÷N" divides the head count, rounding up and
## keeping at least one soldier. Its value shares the COUNT ladder: v <= -1 is ÷(1 - v), v >= 0
## adds v soldiers, so a growth gate can be shot from ÷2 up to +N.

const DIVIDE := GateEffect.Kind.DIVIDE


func _army(total: int) -> SimWorld:
	return SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, total - 1)


func test_divide_by_two_rounds_up() -> void:
	var w := _army(7)
	SimTestKit.put_gate(w, DIVIDE, -1.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 4)


func test_divide_by_three() -> void:
	var w := _army(10)
	SimTestKit.put_gate(w, DIVIDE, -2.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 4)


func test_a_lone_soldier_survives_a_divide() -> void:
	var w := _army(1)
	SimTestKit.put_gate(w, DIVIDE, -4.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 1)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_the_reserve_pays_first() -> void:
	var w := _army(SoldierStore.CAPACITY + 100)
	SimTestKit.put_gate(w, DIVIDE, -1.0)
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 200)
	assert_eq(w.reserve_count, 0)
	assert_eq(w.soldier_count, 200)


func test_a_divide_ladder_shot_past_zero_adds_soldiers() -> void:
	var w := _army(3)
	var i := SimTestKit.put_growth_gate(w, DIVIDE, -1.0, 1.0, 4, 10.0, 0.0)
	SimTestKit.state(w).gates.level[i] = 3
	w.step(SimTestKit.input())
	assert_eq(w.soldier_total, 5, "÷2 shot up to +2")


func _row(templates: Array, soldiers: int) -> SimState:
	var w := SimTestKit.world(
		{"gates.templates": templates}, RunConfig.Mode.BATTLE, 2, soldiers - 1
	)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	return st


func test_a_plain_divide_template_gives_its_divisor() -> void:
	var two := [
		{
			"weight": 1,
			"gates": [{"effect": "divide", "start": -2}, {"effect": "count", "start": 0.5}]
		}
	]
	var st := _row(two, 20)
	var found := false
	for j in st.gates.count:
		if st.gates.effect[j] == DIVIDE:
			found = true
			assert_eq(st.gates.value(j), -2.0, "÷3")
	assert_true(found)


func test_a_divide_growth_gate_climbs_from_its_divisor_to_soldiers() -> void:
	# 20 soldiers: ÷2 (-1) up to +2 N = +40, one soldier per level.
	var growing := [
		{
			"weight": 1,
			"gates":
			[
				{"effect": "divide", "start": -1, "top": 2.0},
				{"effect": "count", "start": 0.5},
			],
		}
	]
	var st := _row(growing, 20)
	for j in st.gates.count:
		if st.gates.effect[j] == DIVIDE:
			assert_true(st.gates.is_growth(j))
			assert_eq(st.gates.base[j], -1.0, "starts at ÷2")
			assert_eq(st.gates.step[j], 1.0)
			assert_eq(st.gates.base[j] + (st.gates.levels[j] - 1) * st.gates.step[j], 40.0)
