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


func test_the_generator_turns_negative_gates_into_divides() -> void:
	var o := {
		"gates.budget.negative_chance": 1.0,
		"gates.divide.chance": 1.0,
		"gates.growth.chance": 0.0,
	}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 2, 59)
	var st := SimTestKit.state(w)
	var divides := 0
	for k in 100:
		GateRowSim.spawn_row(st)
		var g := st.gates
		for j in g.count:
			assert_ne(g.effect[j] == GateEffect.Kind.COUNT and g.value(j) < 0.0, true, "no −N")
			if g.effect[j] == DIVIDE:
				divides += 1
				assert_eq(g.value(j), -1.0, "÷2 (divide.divisor 2)")
		while g.count > 0:
			g.remove(g.count - 1)
	assert_gt(divides, 50)


func test_a_negative_start_growth_gate_can_start_as_a_divide() -> void:
	var o := {
		"gates.growth.chance": 1.0,
		"gates.growth.negative_start_chance": 1.0,
		"gates.divide.chance": 1.0,
		"gates.budget.negative_chance": 0.0,
	}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 3, 59)
	var st := SimTestKit.state(w)
	var ladders := 0
	for k in 200:
		GateRowSim.spawn_row(st)
		var g := st.gates
		for j in g.count:
			if g.effect[j] == DIVIDE:
				ladders += 1
				assert_true(g.is_growth(j))
				assert_eq(g.base[j], -1.0, "starts at ÷2")
				assert_eq(g.step[j], 1.0)
				assert_gt(g.base[j] + (g.levels[j] - 1) * g.step[j], 0.0, "ends adding soldiers")
		while g.count > 0:
			g.remove(g.count - 1)
	assert_gt(ladders, 0)
