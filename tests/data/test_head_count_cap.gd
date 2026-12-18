extends GutTest
## P4-A4 (D29, GAME_BALANCE.md 17): the real gates.json counts an army as N = clamp(total soldiers,
## scale.floor 16, scale.cap 70) for every soldier number a gate row or a barrel shows. Each real
## template is built alone at the boundary head counts, so a data change that moves a number, the
## spawn-time comparison or a negative start fails here with the template and head count named.

const TOTALS: PackedInt32Array = [69, 70, 71, 100, 300, 400]
const COUNT := GateEffect.Kind.COUNT


func _docs() -> Dictionary:
	var d := {}
	for file in DataRegistry.FILES:
		var path := "%s/%s.json" % [DataRegistry.DATA_DIR, file]
		d[file] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d


## A world of `total` soldiers on the real data, its gate rows drawn only from template `t`.
func _world(total: int, t: int = -1) -> SimWorld:
	var d := _docs()
	if t >= 0:
		d["gates"]["templates"] = [d["gates"]["templates"][t]]
	var reg := DataRegistry.from_dicts(d)
	assert_true(reg.is_valid(), str(reg.errors))
	return SimWorld.new(RunConfig.new(1, RunConfig.Mode.BATTLE, total - 1), reg)


func _templates() -> Array:
	return _docs()["gates"]["templates"]


func test_the_real_cap_is_70() -> void:
	var g := DataRegistry.load_dir().gates
	assert_eq([g.scale_floor, g.scale_cap], [16, 70])


func test_the_head_count_stops_at_70() -> void:
	for case in [[1, 16], [16, 16], [69, 69], [70, 70], [71, 70], [100, 70], [300, 70], [400, 70]]:
		var w := _world(case[0])
		assert_eq(w.soldier_total, case[0], "the army itself is not capped")
		var n := GateRowSim.effective_head_count(SimTestKit.state(w))
		assert_eq(n, case[1], "%d soldiers" % case[0])


func test_plain_soldier_gates_are_their_share_of_n() -> void:
	# Every plain soldier gate of a template shows round(start x N); a unit gate start x N / cost.
	var templates := _templates()
	for t in templates.size():
		for total in TOTALS:
			var w := _world(total, t)
			var st := SimTestKit.state(w)
			var n := GateRowSim.effective_head_count(st)
			GateRowSim.spawn_row(st)
			for spec: Dictionary in templates[t]["gates"]:
				if spec.has("risk") or spec.has("top") or float(spec.get("start", 0.0)) < -0.5:
					continue
				var expected := _plain_value(st, spec, n)
				if is_nan(expected):
					continue
				assert_true(_shows(st, expected), "template %d, %d soldiers: %s" % [t, total, spec])


func _plain_value(st: SimState, spec: Dictionary, n: int) -> float:
	var start := float(spec["start"])
	match spec["effect"]:
		"count":
			return float(roundi(start * n))
		"unit":
			var unit := st.registry.units[st.registry.unit_index(spec["unit"])]
			return maxf(1.0, roundf(start * n / unit.power_cost))
	return NAN


func _shows(st: SimState, value: float) -> bool:
	for i in st.gates.count:
		if st.gates.levels[i] <= 1 and absf(st.gates.value(i) - value) < 1e-4:
			return true
	return false


func test_rows_stop_growing_at_70_soldiers() -> void:
	# A row without a plain multiply grows up to 70 soldiers and shows the same numbers at 70, 71
	# and 100; at 300 and 400 the wider formation may leave room for fewer gates (reachable_gates),
	# but every gate left is one of the 70-soldier row's.
	var templates := _templates()
	for t in templates.size():
		if _has_plain_multiply(templates[t]):
			continue
		var at_cap := _soldier_numbers(_world(70, t))
		assert_ne(_soldier_numbers(_world(60, t)), at_cap, "template %d still grows below 70" % t)
		for total in [71, 100]:
			assert_eq(_soldier_numbers(_world(total, t)), at_cap, "template %d, %d" % [t, total])
		for total in [300, 400]:
			for gate: Array in _soldier_numbers(_world(total, t)):
				assert_has(at_cap, gate, "template %d, %d" % [t, total])


func test_a_risk_gate_beside_a_multiply_follows_the_multiply() -> void:
	# Not changed by P4-A4: the row's best reward is the multiply's gain, which counts the field
	# (at most 300), not N; so the risk gate's top keeps growing past 70 soldiers.
	var templates := _templates()
	var seen := 0
	for t in templates.size():
		if not _has_plain_multiply(templates[t]) or not _has_count_risk(templates[t]):
			continue
		seen += 1
		var tops := []
		for total in [70, 100, 300]:
			var w := _world(total, t)
			var st := SimTestKit.state(w)
			GateRowSim.spawn_row(st)
			for i in st.gates.count:
				if st.gates.levels[i] > 1 and st.gates.effect[i] == COUNT:
					tops.append(w.gate_max_gain[i])
		assert_eq(tops.size(), 3, "template %d" % t)
		if tops.size() == 3:
			assert_lt(tops[0], tops[1], "template %d" % t)
			assert_lt(tops[1], tops[2], "template %d" % t)
	assert_gt(seen, 0, "gates.json has a risk gate beside a multiply")


static func _has_plain_multiply(template: Dictionary) -> bool:
	for spec: Dictionary in template["gates"]:
		if spec["effect"] == "multiply" and not spec.has("top") and not spec.has("risk"):
			return true
	return false


static func _has_count_risk(template: Dictionary) -> bool:
	for spec: Dictionary in template["gates"]:
		if spec["effect"] == "count" and spec.has("risk"):
			return true
	return false


func _soldier_numbers(w: SimWorld) -> Array:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var out := []
	for i in st.gates.count:
		var kind := st.gates.effect[i]
		if kind == COUNT or kind == GateEffect.Kind.UNIT:
			out.append([kind, st.gates.base[i], st.gates.levels[i], st.gates.step[i]])
	out.sort()
	return out


func test_a_barrels_soldier_reward_is_its_share_of_n() -> void:
	# obstacles.json count ratio 0.15: 69 -> 10, 70 and up -> 11 (100 used to give 15).
	for total in TOTALS:
		var st := SimTestKit.state(_world(total))
		var o := st.registry.obstacles
		var amount := CrateSim._amount(st, o, CrateReward.Kind.COUNT)
		var n := mini(total, 70)
		assert_eq(amount, maxf(1.0, roundf(o.count_ratio * n)), "%d soldiers" % total)


func test_the_spawn_comparison_and_the_live_gold_frame_agree_at_spawn() -> void:
	# gate_compare_gain, the generator's base, is the soldiers the row's best plain (unsealed) gate
	# gives at spawn as the player reads it; the live gold frame (D30) reads the same numbers then.
	for t in _templates().size():
		for total in TOTALS:
			var w := _world(total, t)
			GateRowSim.spawn_row(SimTestKit.state(w))
			var compare := w.gate_compare_gain
			var gains := w.gate_gain
			var gold := w.gate_beats_safe
			for i in w.gate_count:
				var label := "template %d, %d" % [t, total]
				if not is_nan(compare[i]):
					assert_almost_eq(compare[i], _row_best(w, i, false), 1e-4, label)
				var spawn_rule := w.gate_levels[i] > 1 and gains[i] > compare[i]
				assert_eq(gold[i] == 1, spawn_rule, label)


func test_risk_gates_keep_their_shape_past_the_cap() -> void:
	# A soldier risk gate tops out at its risk x the row's best reward, never takes more than 60% of
	# the real army, and starts below zero.
	var risks := {"low": 1.8, "normal": 2.0, "high": 2.5}
	var templates := _templates()
	for t in templates.size():
		for spec: Dictionary in templates[t]["gates"]:
			if spec.get("effect") != "count" or not spec.has("risk"):
				continue
			for total in TOTALS:
				var w := _world(total, t)
				var st := SimTestKit.state(w)
				GateRowSim.spawn_row(st)
				var g := st.gates
				var label := "template %d, %d soldiers" % [t, total]
				for i in g.count:
					if g.levels[i] <= 1 or g.effect[i] != COUNT:
						continue
					var top := g.base[i] + (g.levels[i] - 1) * g.step[i]
					var best: float = g.compare_gain[i]
					var base := _row_best(w, i, true)
					assert_almost_eq(top, roundf(risks[spec["risk"]] * base), 1.0, label)
					assert_lt(g.base[i], 0.0, label)
					assert_gte(g.base[i], -floorf(0.6 * total), label)
					assert_true(is_nan(best) or top > best, label)


## The best reward of the row beside gate i in basic soldiers as the player reads it (a unit gate
## by its power cost): with sealed gates, the generator's base for the risk top (0.55 x N when the
## row has none); without, the spawn-time comparison (NAN when the row has none).
func _row_best(w: SimWorld, i: int, with_sealed: bool) -> float:
	var st := SimTestKit.state(w)
	var gains := w.gate_gain
	var best := NAN
	for j in w.gate_count:
		if j == i or w.gate_levels[j] > 1 or is_nan(gains[j]) or gains[j] <= 0.0:
			continue
		if w.gate_seal_hp[j] > 0.0 and not with_sealed:
			continue
		var gain := gains[j]
		if st.gates.effect[j] == GateEffect.Kind.UNIT:
			gain *= st.registry.units[st.gates.unit[j]].power_cost
		best = gain if is_nan(best) else maxf(best, gain)
	if is_nan(best) and with_sealed:
		return roundf(0.55 * GateRowSim.effective_head_count(st))
	return best
