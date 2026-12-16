extends GutTest
## data/gates.json (D23, GAME_BALANCE.md section 11): the real file matches the documented numbers,
## and each kind of template mistake is rejected with a message naming the field.


func test_real_gates_match_game_balance() -> void:
	var g := DataRegistry.load_dir().gates
	assert_eq([g.scale_floor, g.scale_cap], [10, 300])
	assert_eq(g.growth_max_levels, 100)
	assert_almost_eq(g.growth_hit_rate, 0.55, 1e-6)
	assert_almost_eq(g.growth_fill_share, 0.9, 1e-6)
	assert_eq(g.bonus_cap(GateEffect.Kind.ATK), 4.0, "ATK +400%")
	assert_eq(g.bonus_cap(GateEffect.Kind.SPD), 2.0, "SPD +200%")
	assert_eq(g.bonus_cap(GateEffect.Kind.RANGE), 0.5, "RANGE +50%")
	assert_eq(g.bonus_cap(GateEffect.Kind.COUNT), INF, "count gates are not bonuses")
	assert_gt(g.templates.size(), 0)


func test_most_real_templates_hold_a_growth_gate_from_a_negative_start() -> void:
	# D23: gates mostly start red and are shot blue. A soldier risk gate (P4-A1.5) starts below zero
	# whenever its risk turns positive part-way up.
	var weight := 0.0
	var negative_growth := 0.0
	var g := DataRegistry.load_dir().gates
	for t in g.templates:
		weight += t.weight
		for spec in t.gates:
			var risky := spec.risk >= 0 and spec.kind == GateEffect.Kind.COUNT
			if (
				spec.is_growth()
				and (spec.start < 0.0 or risky and g.risk_positive_at[spec.risk] > 0)
			):
				negative_growth += t.weight
				break
	assert_gt(negative_growth / weight, 0.5)


func test_a_growth_gate_with_one_level_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["growth"]["max_levels"] = 1
	_assert_rejected(docs, "gates.json: growth.max_levels")


func test_gates_file_is_required() -> void:
	var docs := _real_docs()
	docs.erase("gates")
	_assert_rejected(docs, "gates.json: file missing")


func _first_gate(docs: Dictionary) -> Dictionary:
	return docs["gates"]["templates"][0]["gates"][0]


func test_more_than_three_gates_in_a_template_is_rejected() -> void:
	var docs := _real_docs()
	var gates: Array = docs["gates"]["templates"][0]["gates"]
	for k in 4 - gates.size():
		gates.append({"effect": "count", "start": 1.0})
	_assert_rejected(docs, "gates.json: templates[0].gates: expected 1 to 3 items")


func test_an_unknown_effect_is_rejected() -> void:
	var docs := _real_docs()
	_first_gate(docs)["effect"] = "teleport"
	_assert_rejected(docs, "gates.json: templates[0].gates[0].effect: unknown effect 'teleport'")


func test_a_growth_gate_that_does_not_rise_is_rejected() -> void:
	var docs := _real_docs()
	_first_gate(docs).erase("risk")
	_first_gate(docs)["start"] = 3.0
	_first_gate(docs)["top"] = 2.0
	_assert_rejected(docs, "gates.json: templates[0].gates[0].top: a growth gate must rise")


func test_a_sealed_growth_gate_is_rejected() -> void:
	var docs := _real_docs()
	_first_gate(docs)["seal_seconds"] = 2.0
	_assert_rejected(docs, "gates.json: templates[0].gates[0].seal_seconds")


func test_a_unit_gate_needs_a_known_unit() -> void:
	var docs := _real_docs()
	_first_gate(docs).erase("top")
	_first_gate(docs)["effect"] = "unit"
	_first_gate(docs)["unit"] = "dragon"
	_assert_rejected(docs, "gates.json: templates[0].gates[0].unit: no such id in units.json")


func test_only_a_unit_gate_names_a_unit() -> void:
	var docs := _real_docs()
	_first_gate(docs)["unit"] = "shotgun"
	_assert_rejected(docs, "gates.json: templates[0].gates[0].unit: only a unit gate")


func test_a_multiplier_off_its_step_is_rejected() -> void:
	var docs := _real_docs()
	_first_gate(docs).erase("top")
	_first_gate(docs)["effect"] = "multiply"
	_first_gate(docs)["start"] = 1.25
	_assert_rejected(docs, "gates.json: templates[0].gates[0].a multiplier must be")


func test_a_bonus_above_its_cap_is_rejected() -> void:
	var docs := _real_docs()
	_first_gate(docs).erase("top")
	_first_gate(docs)["effect"] = "range"
	_first_gate(docs)["start"] = 0.6
	_assert_rejected(docs, "gates.json: templates[0].gates[0].a bonus must be")


func test_a_divide_gate_must_start_at_a_divisor() -> void:
	var docs := _real_docs()
	_first_gate(docs)["effect"] = "divide"
	_first_gate(docs)["start"] = -0.5
	_assert_rejected(docs, "gates.json: templates[0].gates[0].start: a divide gate starts")


func test_a_multiply_step_that_does_not_divide_one_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["effects"]["multiply"]["round"] = 0.3
	_assert_rejected(docs, "gates.json: effects.multiply.round: must divide 1")


func test_templates_without_any_weight_are_rejected() -> void:
	var docs := _real_docs()
	for t: Dictionary in docs["gates"]["templates"]:
		t["weight"] = 0
	_assert_rejected(docs, "gates.json: templates: at least one template")


func _real_docs() -> Dictionary:
	var docs := {}
	for file in DataRegistry.FILES:
		docs[file] = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % file))
	return docs


func _assert_rejected(docs: Dictionary, expected: String) -> void:
	var registry := DataRegistry.from_dicts(docs)
	assert_false(registry.is_valid(), "data with a mistake must be rejected")
	var found := false
	for error in registry.errors:
		found = found or error.begins_with(expected)
	assert_true(found, "expected an error starting with '%s', got %s" % [expected, registry.errors])


func test_risk_gates_name_a_known_risk_and_no_top_of_their_own() -> void:
	# P4-A1.5: a risk gate's top (and a soldier gate's start) come from its row.
	var docs := _real_docs()
	_first_gate(docs)["risk"] = "extreme"
	_assert_rejected(docs, "gates.json: templates[0].gates[0].risk: one of low, normal, high")
	docs = _real_docs()
	_first_gate(docs)["top"] = 2.0
	_assert_rejected(docs, "gates.json: templates[0].gates[0].top: a risk gate takes its top")
	docs = _real_docs()
	_first_gate(docs)["start"] = -1.0
	_assert_rejected(docs, "gates.json: templates[0].gates[0].start: a soldier risk gate")
	docs = _real_docs()
	_first_gate(docs)["effect"] = "multiply"
	_assert_rejected(docs, "gates.json: templates[0].gates[0].risk: only soldier and divide")
