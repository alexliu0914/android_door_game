extends GutTest
## GateValues (GAME_BALANCE.md 5.1): turning a value v into the number a gate applies, and growth
## ladders. Uses the real data/gates.json numbers via the test fixture (same as production).

const COUNT := GateEffect.Kind.COUNT
const MULT := GateEffect.Kind.MULTIPLY
const ATK := GateEffect.Kind.ATK
const SPD := GateEffect.Kind.SPD
const RANGE := GateEffect.Kind.RANGE

var _def: GatesDef


func before_each() -> void:
	_def = SimTestKit.registry().gates


func _army(field_dps: float = 600.0, atk: float = 0.0, total: int = 100) -> GateValues.Army:
	var army := GateValues.Army.new()
	army.field_dps = field_dps
	army.total_soldiers = total
	army.unit_dps = 20.0
	army.atk_bonus = atk
	return army


func test_count_converts_v_by_dps_ratio() -> void:
	# 0.3 of a 600 dps army is 180 dps, 9 soldiers of 20 dps.
	assert_eq(GateValues.plain_amount(_def, COUNT, 0.3, _army()), 9.0)


func test_count_scales_by_head_count_when_the_basic_unit_deals_no_damage() -> void:
	# A unit with damage 0 (allowed by the schema, used by tests that must not kill) has DPS 0;
	# the DPS ratio would be 0 / 0.
	var army := _army(0.0, 0.0, 20)
	army.unit_dps = 0.0
	assert_eq(GateValues.plain_amount(_def, COUNT, 0.5, army), 10.0)
	assert_eq(GateValues.plain_amount(_def, COUNT, -0.25, army), -5.0)


func test_a_positive_count_is_at_least_one_soldier() -> void:
	assert_eq(GateValues.plain_amount(_def, COUNT, 0.01, _army()), 1.0)


func test_a_negative_count_is_at_most_minus_one() -> void:
	assert_eq(GateValues.plain_amount(_def, COUNT, -0.001, _army()), -1.0)
	assert_eq(GateValues.plain_amount(_def, COUNT, -0.3, _army()), -9.0)


func test_multiply_is_one_plus_v_rounded_to_a_tenth() -> void:
	assert_almost_eq(GateValues.plain_amount(_def, MULT, 0.34, _army()), 1.3, 1e-5)
	assert_almost_eq(
		GateValues.plain_amount(_def, MULT, 0.01, _army()), 1.1, 1e-5, "at least 1+round"
	)


func test_plain_multiply_adds_at_least_one_soldier() -> void:
	# x1.2 on 3 soldiers floors back to 3: the gate would do nothing.
	var m := GateValues.plain_amount(_def, MULT, 0.2, _army(600.0, 0.0, 3))
	assert_almost_eq(m, 1.4, 1e-5)
	assert_gte(floori(3 * m + 1e-6), 4)


func test_multiply_is_not_available_when_no_plain_factor_adds_a_soldier() -> void:
	# One soldier needs x2 to gain anyone, above plain_max 1.9.
	assert_false(GateValues.is_available(_def, MULT, _army(600.0, 0.0, 1)))
	assert_true(GateValues.is_available(_def, MULT, _army(600.0, 0.0, 2)))


func test_plain_multiply_never_reaches_two() -> void:
	assert_almost_eq(GateValues.plain_amount(_def, MULT, 3.0, _army()), 1.9, 1e-5)


func test_atk_scales_v_by_the_bonus_already_held() -> void:
	assert_almost_eq(GateValues.plain_amount(_def, ATK, 0.3, _army(600.0, 0.0)), 0.3, 1e-5)
	assert_almost_eq(GateValues.plain_amount(_def, ATK, 0.3, _army(600.0, 1.0)), 0.6, 1e-5)


func test_atk_is_at_least_one_step_and_at_most_the_room_left() -> void:
	assert_almost_eq(GateValues.plain_amount(_def, ATK, 0.001, _army()), 0.05, 1e-5)
	assert_almost_eq(GateValues.plain_amount(_def, ATK, 5.0, _army(600.0, 3.9)), 0.1, 1e-5)


func test_range_amount_is_fixed_and_limited_by_the_room_left() -> void:
	var army := _army()
	assert_almost_eq(GateValues.plain_amount(_def, RANGE, 0.9, army), 0.2, 1e-5)
	army.range_bonus = 0.4
	assert_almost_eq(GateValues.plain_amount(_def, RANGE, 0.9, army), 0.1, 1e-5)


func test_a_bonus_with_less_room_than_one_step_is_not_available() -> void:
	assert_true(GateValues.is_available(_def, ATK, _army(600.0, 3.95)))
	assert_false(GateValues.is_available(_def, ATK, _army(600.0, 3.96)))
	assert_true(GateValues.is_available(_def, COUNT, _army(600.0, 3.99)))


## Every value of the ladder, lowest first.
func _values(ladder: GateValues.Ladder) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in ladder.levels:
		out.append(ladder.base + k * ladder.step)
	return out


func test_a_ladder_moves_one_rounding_unit_per_level() -> void:
	var ladder := GateValues.Ladder.new()
	# v 0.045 to 0.24 rounds to x1.1 and x1.2: two levels, 0.1 apart.
	assert_true(GateValues.build_ladder(_def, MULT, 0.045, 0.24, _army(), ladder))
	assert_almost_eq(ladder.base, 1.1, 1e-5)
	assert_almost_eq(ladder.step, 0.1, 1e-5)
	assert_eq(ladder.levels, 2)
	# 0.1 to 0.56 of a 600 dps army of 20 dps soldiers: +3 to +17 soldiers, every whole number.
	assert_true(GateValues.build_ladder(_def, COUNT, 0.1, 0.56, _army(), ladder))
	assert_eq([ladder.base, ladder.step, ladder.levels], [3.0, 1.0, 15])


func test_a_negative_start_count_ladder_crosses_zero_one_soldier_at_a_time() -> void:
	var ladder := GateValues.Ladder.new()
	assert_true(GateValues.build_ladder(_def, COUNT, -0.1, 0.56, _army(), ladder))
	# -3 to +17: every whole number in between, so 0 is a level of its own.
	assert_eq([ladder.base, ladder.step, ladder.levels], [-3.0, 1.0, 21])
	assert_true(_values(ladder).has(0.0))


func test_a_wide_range_widens_the_step_to_a_round_multiple_of_max_levels() -> void:
	# 300 soldiers: +30 to +168 is 139 levels at one soldier each, over the 100 cap.
	var ladder := GateValues.Ladder.new()
	var army := _army(6000.0, 0.0, 300)
	assert_true(GateValues.build_ladder(_def, COUNT, 0.1, 0.56, army, ladder))
	assert_eq(ladder.step, 2.0, "ceil(138 / 99) soldiers")
	assert_lte(ladder.levels, _def.growth_max_levels)
	var top := ladder.base + (ladder.levels - 1) * ladder.step
	assert_lte(top, 168.0)
	assert_gt(top, 168.0 - ladder.step, "the top is the last step that fits under the full value")


func test_the_widened_step_of_a_multiplier_is_a_multiple_of_its_round() -> void:
	var def := SimTestKit.registry({"gates.growth.max_levels": 5}).gates
	var ladder := GateValues.Ladder.new()
	# x1.1 to x1.6 is 6 levels; 5 are allowed, so the step becomes ceil(0.5 / 4 / 0.1) x 0.1.
	assert_true(GateValues.build_ladder(def, MULT, 0.045, 0.56, _army(), ladder))
	assert_almost_eq(ladder.step, 0.2, 1e-5)
	assert_eq(ladder.levels, 3)
	assert_almost_eq(ladder.base + 2 * ladder.step, 1.5, 1e-5)


func test_a_ladder_is_strictly_increasing_and_has_at_least_two_levels() -> void:
	for kind: GateEffect.Kind in [COUNT, MULT, ATK, SPD]:
		var ladder := GateValues.Ladder.new()
		assert_true(GateValues.build_ladder(_def, kind, 0.1, 0.56, _army(), ladder))
		assert_gte(ladder.levels, 2)
		assert_gt(ladder.step, 0.0)


func test_a_capped_ladder_stops_at_the_room_left() -> void:
	var ladder := GateValues.Ladder.new()
	assert_true(GateValues.build_ladder(_def, ATK, 0.1, 5.0, _army(600.0, 3.0), ladder))
	var values := _values(ladder)
	assert_almost_eq(values[values.size() - 1], 1.0, 1e-5, "room left is 4.0 - 3.0")
	assert_almost_eq(values[0], 0.4, 1e-5)
	assert_almost_eq(ladder.step, 0.05, 1e-5)


func test_a_ladder_that_cannot_fit_two_levels_under_the_cap_is_refused() -> void:
	var ladder := GateValues.Ladder.new()
	# The start alone (0.5) is above the 0.1 left.
	assert_false(GateValues.build_ladder(_def, ATK, 0.1, 1.0, _army(600.0, 3.9), ladder))
	# 0.5 is left under a start of 0.45: two levels fit.
	assert_true(GateValues.build_ladder(_def, ATK, 0.1, 1.0, _army(600.0, 3.5), ladder))
	assert_eq(ladder.levels, 2)
