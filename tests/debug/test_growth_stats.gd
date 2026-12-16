extends GutTest
## GrowthStats closes every gate row exactly once, whatever the squad passes (PR #6 review): an
## unbroken sealed gate (GATE_SEALED_PASSED, no reward), a broken one (an ordinary pass), the growth
## gate of the same row; a growth gate the squad did not take still counts as one that appeared,
## nothing is counted twice and only real rewards reach the sources.

const COUNT := GateEffect.Kind.COUNT
const LEFT := Vector2(-4.5, 0.0)
const RIGHT := Vector2(0.0, 4.5)


## A row of a growth soldier gate on the left and a +20 soldier gate on the right (sealed with
## `seal` hit points, 0 for open), arriving in a few steps; the squad stands on `side`.
func _play(side: float, seal: float) -> Array:
	var w := SimTestKit.world(
		{"units.units.0.damage": 0, "battle.arena.scroll_speed": 5.0}, RunConfig.Mode.BATTLE, 1, 9
	)
	var st := SimTestKit.state(w)
	SimTestKit.put_growth_gate(w, COUNT, -10.0, 1.0, 31, 1e9, -2.0, LEFT, 0)
	var sealed := SimTestKit.put_gate(w, COUNT, 20.0, -2.0, RIGHT, 0)
	st.gates.seal_hp[sealed] = seal
	st.gates.seal_max[sealed] = seal
	st.squad_x = side
	var stats := GrowthStats.new(st.registry)
	var events := SimEventBuffer.new()
	var before := w.soldier_total
	for k in 120:
		stats.before_step(w)
		w.step(SimInput.new())
		events = w.drain_events(events)
		stats.after_step(w, events)
	var r := {}
	stats.add_to(r)
	return [r, w.soldier_total - before]


func test_an_unbroken_sealed_gate_closes_its_row_and_pays_nothing() -> void:
	var out := _play(2.0, 1e9)
	var r: Dictionary = out[0]
	assert_eq(out[1], 0, "the seal was not broken: no soldiers")
	var gates: Array = r["growth_gates"]
	assert_eq(gates.size(), 1, "the growth gate beside it is counted")
	assert_false(gates[0]["chosen"], "the squad took the sealed gate")
	assert_eq(gates[0]["row"], "sealed")
	assert_false(r["sources"].has("gate_count"), "no reward from an unbroken seal")


func test_a_broken_sealed_gate_is_an_ordinary_pass() -> void:
	var out := _play(2.0, 0.0)
	var r: Dictionary = out[0]
	assert_eq(out[1], 20)
	assert_almost_eq(float(r["sources"]["gate_count"]), 20.0, 1e-4)
	var gates: Array = r["growth_gates"]
	assert_eq(gates.size(), 1)
	assert_false(gates[0]["chosen"])


func test_taking_the_growth_gate_of_the_row() -> void:
	var out := _play(-2.0, 1e9)
	var r: Dictionary = out[0]
	var gates: Array = r["growth_gates"]
	assert_eq(gates.size(), 1)
	assert_true(gates[0]["chosen"])
	assert_almost_eq(float(gates[0]["gain"]), float(out[1]), 1e-4)
	assert_almost_eq(float(r["sources"]["gate_count_growth"]), float(out[1]), 1e-4)


func test_each_row_is_settled_once() -> void:
	# 120 steps run well past the pass: a second settlement would add a second record or reward.
	for case in [[2.0, 1e9], [2.0, 0.0], [-2.0, 1e9]]:
		var out := _play(case[0], case[1])
		var r: Dictionary = out[0]
		assert_eq((r["growth_gates"] as Array).size(), 1)
		var paid := 0.0
		for key: String in r["sources"]:
			if key.begins_with("gate_"):
				paid += float(r["sources"][key])
		assert_almost_eq(paid, float(out[1]), 1e-4, "sources = what the army gained")


func test_rows_the_boss_clears_count_as_appeared_but_not_passed() -> void:
	var w := SimTestKit.world({"battle.arena.scroll_speed": 5.0}, RunConfig.Mode.BATTLE, 1, 9)
	var st := SimTestKit.state(w)
	SimTestKit.put_growth_gate(w, COUNT, -10.0, 1.0, 31, 1e9, -20.0, LEFT, 0)
	SimTestKit.put_gate(w, COUNT, 20.0, -20.0, RIGHT, 0)
	var stats := GrowthStats.new(st.registry)
	var events := SimEventBuffer.new()
	var input := SimInput.new()
	stats.before_step(w)
	input.skip_to_boss = true
	w.step(input)
	events = w.drain_events(events)
	stats.after_step(w, events)
	var r := {}
	stats.add_to(r)
	var gates: Array = r["growth_gates"]
	assert_eq(gates.size(), 1)
	assert_true(gates[0]["cleared"])
	assert_false(gates[0]["chosen"])
	assert_false(gates[0].has("window"), "no shooting window to judge")
