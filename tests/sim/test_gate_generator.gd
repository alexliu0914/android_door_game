extends GutTest
## Gate row generator v2 (D23, ARCHITECTURE.md 4.11, GAME_BALANCE.md section 11): rows come from
## the weighted templates of gates.json, soldier numbers scale with the effective head count
## N = max(soldiers, scale.floor), and the row schedule comes from levels.json. Test gates.json
## has one template, a -1.5N .. +2.5N growth gate beside a plain +0.5N, and scale.floor 6.

const COUNT := GateEffect.Kind.COUNT
const MULT := GateEffect.Kind.MULTIPLY
const ATK := GateEffect.Kind.ATK
const ROWS := 200


## One row as an Array of dictionaries (effect, x_min, x_max, ladder, seal), left to right.
func _make_row(w: SimWorld) -> Array:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var g := st.gates
	var gates := []
	for i in g.count:
		(
			gates
			. append(
				{
					"effect": g.effect[i],
					"x0": g.x_min[i],
					"x1": g.x_max[i],
					"ladder": SimTestKit.ladder_of(g, i),
					"level_hp": g.level_hp[i],
					"seal": g.seal_max[i],
				}
			)
		)
	gates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["x0"] < b["x0"])
	while g.count > 0:
		g.remove(g.count - 1)
	return gates


## A world of `soldiers` (head count), gates.json templates replaced by `templates`.
func _world(soldiers: int, templates: Array = [], seed_value: int = 1) -> SimWorld:
	var o := {}
	if not templates.is_empty():
		o["gates.templates"] = templates
	return SimTestKit.world(o, RunConfig.Mode.BATTLE, seed_value, soldiers - 1)


func _rows(seed_value: int, n: int) -> Array:
	var w := _world(10, [], seed_value)
	var rows := []
	for k in n:
		rows.append(_make_row(w))
	return rows


func test_a_row_is_its_template_filling_the_lane() -> void:
	var row := _make_row(_world(10))
	assert_eq(row.size(), 2)
	assert_almost_eq(row[0]["x0"], -4.5, 1e-4)
	assert_almost_eq(row[1]["x1"], 4.5, 1e-4)
	assert_almost_eq(row[0]["x1"], row[1]["x0"], 1e-4, "no gap between gates")


func test_soldier_numbers_scale_with_the_head_count() -> void:
	# 20 soldiers: the growth gate runs -30 .. +50, the plain gate is +10.
	var row := _make_row(_world(20))
	var growth: Dictionary = row[0] if row[0]["ladder"].size() > 1 else row[1]
	var plain: Dictionary = row[1] if growth == row[0] else row[0]
	assert_eq(growth["ladder"][0], -30.0)
	assert_eq(growth["ladder"][growth["ladder"].size() - 1], 50.0)
	assert_eq(plain["ladder"], PackedFloat32Array([10.0]))


func test_a_small_army_counts_as_scale_floor() -> void:
	# One soldier counts as 6: -9 .. +15 and +3.
	var row := _make_row(_world(1))
	var values := []
	for gate: Dictionary in row:
		values.append(gate["ladder"][0])
	values.sort()
	assert_eq(values, [-9.0, 3.0])


func test_templates_are_drawn_by_weight() -> void:
	var templates := [
		{"weight": 3, "gates": [{"effect": "count", "start": 1.0}]},
		{"weight": 1, "gates": [{"effect": "multiply", "start": 2.0}]},
	]
	var w := _world(10, templates, 4)
	var multiply := 0
	for k in 400:
		if _make_row(w)[0]["effect"] == MULT:
			multiply += 1
	assert_between(multiply, 70, 130, "about a quarter of 400")


func test_the_order_of_a_templates_gates_varies() -> void:
	var left_is_growth := 0
	for row: Array in _rows(3, ROWS):
		if row[0]["ladder"].size() > 1:
			left_is_growth += 1
	assert_between(left_is_growth, 60, 140, "about half of 200")


func test_a_template_with_a_capped_bonus_is_not_drawn() -> void:
	var templates := [
		{
			"weight": 1,
			"gates": [{"effect": "atk", "start": 0.3}, {"effect": "count", "start": 1.0}]
		},
		{"weight": 1, "gates": [{"effect": "count", "start": 2.0}]},
	]
	var w := _world(10, templates)
	SimTestKit.state(w).atk_bonus = 4.0
	for k in 50:
		for gate: Dictionary in _make_row(w):
			assert_ne(gate["effect"], ATK)


func test_a_bonus_never_gives_more_than_the_room_left() -> void:
	var templates := [{"weight": 1, "gates": [{"effect": "atk", "start": 0.3}]}]
	var w := _world(10, templates)
	SimTestKit.state(w).atk_bonus = 3.9
	assert_almost_eq(_make_row(w)[0]["ladder"][0], 0.1, 1e-5)


func test_a_sealed_gate_has_seal_seconds_of_fire_in_hit_points() -> void:
	# 20 rifles of 20 DPS: 400 power, 3 s of it.
	var templates := [
		{"weight": 1, "gates": [{"effect": "count", "start": 3.0, "seal_seconds": 3.0}]}
	]
	var row := _make_row(_world(20, templates))
	assert_almost_eq(row[0]["seal"], 1200.0, 1e-3)
	assert_eq(row[0]["ladder"], PackedFloat32Array([60.0]))


func test_the_same_seed_gives_the_same_rows_and_another_seed_differs() -> void:
	assert_eq(_rows(9, 40), _rows(9, 40))
	assert_ne(_rows(9, 40), _rows(10, 40))


func test_rows_use_only_the_gate_random_stream() -> void:
	var w := SimTestKit.world()
	var st := SimTestKit.state(w)
	var others := [
		st.rng.stream_state(SimRng.Stream.SPAWN),
		st.rng.stream_state(SimRng.Stream.ENEMY),
		st.rng.stream_state(SimRng.Stream.CRIT)
	]
	var gate_before := st.rng.stream_state(SimRng.Stream.GATE)
	_make_row(w)
	assert_ne(st.rng.stream_state(SimRng.Stream.GATE), gate_before)
	assert_eq(
		others,
		[
			st.rng.stream_state(SimRng.Stream.SPAWN),
			st.rng.stream_state(SimRng.Stream.ENEMY),
			st.rng.stream_state(SimRng.Stream.CRIT)
		]
	)


func test_rows_arrive_on_the_level_schedule() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"levels.levels.0.gate_rows.count": 5,
				"levels.levels.0.gate_rows.first_at": 1.0,
				"levels.levels.0.gate_rows.interval": 2.0,
			}
		)
	)
	SimTestKit.run(w, SimTestKit.seconds(0.95))
	assert_eq(w.gate_count, 0, "not before first_delay")
	SimTestKit.run(w, SimTestKit.seconds(0.1))
	var first := w.gate_count
	assert_eq(first, 2, "the test template has two gates")
	assert_almost_eq(w.gate_z[0], -30.0, 1e-4, "at battle.spawn_z")
	SimTestKit.run(w, SimTestKit.seconds(1.8))
	assert_eq(w.gate_count, first, "next row is interval later")
	SimTestKit.run(w, SimTestKit.seconds(0.4))
	assert_gt(w.gate_count, first)


func test_debug_input_spawns_a_row_at_once() -> void:
	var w := SimTestKit.world()
	w.step(SimTestKit.input(0.0, 0, false, true))
	assert_eq(w.gate_count, 2)
	w.step(SimTestKit.input())
	assert_eq(w.gate_count, 2, "only one row")


func test_stress_mode_never_makes_gate_rows() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"levels.levels.0.gate_rows.count": 5,
				"levels.levels.0.gate_rows.first_at": 0.1,
				"levels.levels.0.gate_rows.interval": 1.0,
			},
			RunConfig.Mode.STRESS
		)
	)
	for k in 600:
		w.step(SimTestKit.input(0.0, 0, false, true))
	assert_eq(w.gate_count, 0)
	assert_eq(SimTestKit.state(w).gate_rows_spawned, 0)


func test_a_row_that_does_not_fit_waits_instead_of_being_dropped() -> void:
	var w := SimTestKit.world()
	var st := SimTestKit.state(w)
	# One more row a step, more steps than the store has room for even with 1-gate rows.
	for k in GateStore.CAPACITY + 1:
		w.step(SimTestKit.input(0.0, 0, false, true))
	assert_lte(w.gate_count, GateStore.CAPACITY)
	assert_gt(st.pending_gate_rows, 0, "the store is full, so rows wait")
	var made := st.gate_rows_spawned
	while st.gates.count > 0:
		st.gates.remove(st.gates.count - 1)
	w.step(SimTestKit.input())
	assert_gt(st.gate_rows_spawned, made, "a waiting row arrives once there is room")
	assert_gt(w.gate_count, 0)


func test_a_big_army_counts_as_scale_cap() -> void:
	# Test scale.cap 1000 is out of reach; with 50 the 400-soldier army counts as 50: -75 and +25.
	var o := {"gates.scale.cap": 50}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 399)
	var row := _make_row(w)
	var values := []
	for gate: Dictionary in row:
		values.append(gate["ladder"][0])
	values.sort()
	assert_eq(values, [-75.0, 25.0])
