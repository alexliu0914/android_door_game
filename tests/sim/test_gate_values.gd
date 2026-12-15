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


func test_ladder_rises_strictly_even_when_rounding_would_repeat_values() -> void:
	var ladder := PackedFloat32Array()
	# v 0.045 to 0.24 rounds to 1.1, 1.1, 1.1, 1.2, 1.2 without the adjustment.
	assert_true(GateValues.build_ladder(_def, MULT, 0.045, 0.24, _army(), ladder))
	assert_eq(ladder.size(), 5)
	for k in range(1, ladder.size()):
		assert_gt(ladder[k], ladder[k - 1])
	assert_almost_eq(ladder[0], 1.1, 1e-5)


func test_a_negative_start_count_ladder_crosses_zero_upwards() -> void:
	var ladder := PackedFloat32Array()
	assert_true(GateValues.build_ladder(_def, COUNT, -0.1, 0.56, _army(), ladder))
	assert_lt(ladder[0], 0.0)
	assert_gt(ladder[ladder.size() - 1], 0.0)
	for k in range(1, ladder.size()):
		assert_gt(ladder[k], ladder[k - 1])


func test_a_capped_ladder_is_pulled_down_from_the_top() -> void:
	var ladder := PackedFloat32Array()
	assert_true(GateValues.build_ladder(_def, ATK, 0.1, 5.0, _army(600.0, 3.0), ladder))
	assert_almost_eq(ladder[ladder.size() - 1], 1.0, 1e-5, "room left is 4.0 - 3.0")
	for k in range(1, ladder.size()):
		assert_gt(ladder[k], ladder[k - 1])


func test_a_ladder_that_cannot_fit_under_the_cap_is_refused() -> void:
	var ladder := PackedFloat32Array()
	# 5 distinct levels of at least 0.05 each need 0.25; only 0.1 is left.
	assert_false(GateValues.build_ladder(_def, ATK, 0.1, 1.0, _army(600.0, 3.9), ladder))
