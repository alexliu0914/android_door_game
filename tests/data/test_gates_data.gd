extends GutTest
## data/gates.json: the real file matches GAME_BALANCE.md, and each kind of mistake is rejected
## with a message naming the field.


func test_real_gates_match_game_balance_tables() -> void:
	var g := DataRegistry.load_dir().gates
	assert_eq([g.min_gates, g.max_gates, g.rows_to_end], [2, 3, 15])
	assert_eq([g.budget_base, g.budget_end], [0.35, 0.15])
	assert_eq(g.bonus_cap(GateEffect.Kind.ATK), 4.0, "GAME_BALANCE 5.4: ATK +400%")
	assert_eq(g.bonus_cap(GateEffect.Kind.SPD), 2.0, "GAME_BALANCE 5.4: SPD +200%")
	assert_eq(g.bonus_cap(GateEffect.Kind.RANGE), 0.5, "GAME_BALANCE 5.4: RANGE +50%")
	assert_eq(g.bonus_cap(GateEffect.Kind.COUNT), INF, "count gates are not bonuses")


func test_real_growth_numbers_match_game_balance_5_5() -> void:
	var g := DataRegistry.load_dir().gates
	assert_eq(
		[g.growth_max_levels, g.growth_hp_per_level, g.growth_reference_power], [100, 10.0, 90.0]
	)


func test_a_growth_gate_with_one_level_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["growth"]["max_levels"] = 1
	_assert_rejected(docs, "gates.json: growth.max_levels")


func test_zero_damage_per_level_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["growth"]["hp_per_level"] = 0
	_assert_rejected(docs, "gates.json: growth.hp_per_level")


func test_zero_reference_power_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["growth"]["reference_power"] = 0
	_assert_rejected(docs, "gates.json: growth.reference_power")


func test_gates_file_is_required() -> void:
	var docs := _real_docs()
	docs.erase("gates")
	_assert_rejected(docs, "gates.json: file missing")


func test_more_than_three_gates_per_row_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["rows"]["max_gates"] = 4
	_assert_rejected(docs, "gates.json: rows.max_gates: must be <= 3")


func test_min_gates_above_max_gates_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["rows"]["min_gates"] = 3
	docs["gates"]["rows"]["max_gates"] = 2
	_assert_rejected(docs, "gates.json: rows.min_gates: must be <= rows.max_gates")


func test_inverted_value_band_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["budget"]["best_min"] = 1.2
	_assert_rejected(docs, "gates.json: budget.best_min: must be <= budget.best_max")


func test_positive_negative_gate_value_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["budget"]["negative_value"] = 0.3
	_assert_rejected(docs, "gates.json: budget.negative_value: must be <= -0.01")


func test_growth_start_above_full_value_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["growth"]["start_ratio"] = 2.0
	_assert_rejected(docs, "gates.json: growth.start_ratio: must be <= growth.full_ratio")


func test_bonus_step_above_its_cap_is_rejected() -> void:
	var docs := _real_docs()
	docs["gates"]["effects"]["spd"]["round"] = 3.0
	_assert_rejected(docs, "gates.json: effects.spd.round")


func test_gates_without_a_count_weight_are_rejected() -> void:
	# COUNT has no cap, so it is the effect that can always be drawn. Without it, capped bonuses
	# could leave a row with nothing to draw.
	var docs := _real_docs()
	docs["gates"]["effects"]["count"]["weight"] = 0
	_assert_rejected(docs, "gates.json: effects.count.weight: must be above 0")


func test_a_range_amount_off_its_rounding_step_is_rejected() -> void:
	# The amount is shown as is but applied snapped to the step: 0.01 on a 0.05 step shows +1%
	# and gives nothing.
	var docs := _real_docs()
	docs["gates"]["effects"]["range"]["amount"] = 0.01
	_assert_rejected(
		docs, "gates.json: effects.range.amount: must be a whole number of round steps"
	)


func test_a_bonus_cap_off_its_rounding_step_is_rejected() -> void:
	# The last gate before the cap is sized to the room left: with a cap of 0.52 on a 0.05 step
	# it shows +7% and, applied snapped to the step, gives +5%.
	var docs := _real_docs()
	docs["gates"]["effects"]["atk"]["cap"] = 0.52
	_assert_rejected(docs, "gates.json: effects.atk.cap: must be a whole number of round steps")


func test_a_plain_multiply_ceiling_off_its_rounding_step_is_rejected() -> void:
	# The ceiling is shown as is but applied snapped: 1.86 on a 0.1 step shows x1.86 and gives x1.9.
	var docs := _real_docs()
	docs["gates"]["effects"]["multiply"]["plain_max"] = 1.86
	_assert_rejected(
		docs, "gates.json: effects.multiply.plain_max: must be a whole number of round steps"
	)


func test_a_multiply_step_that_does_not_divide_one_is_rejected() -> void:
	# Multipliers sit on the grid 1, 1 + round, ...; with round 0.3 the x1.3 floor is off a grid
	# measured from 0 and would be applied as x1.2.
	var docs := _real_docs()
	docs["gates"]["effects"]["multiply"]["round"] = 0.3
	docs["gates"]["effects"]["multiply"]["plain_max"] = 1.8
	_assert_rejected(docs, "gates.json: effects.multiply.round: must divide 1")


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
