extends GutTest
## Gate numbers (D23, ARCHITECTURE.md 4.11): the room under a bonus cap, the smallest multiplier
## that adds a soldier, and growth ladders between two values. The P2 value budget (v to amount)
## is gone; templates now give values directly.

const COUNT := GateEffect.Kind.COUNT
const MULT := GateEffect.Kind.MULTIPLY
const ATK := GateEffect.Kind.ATK
const SPD := GateEffect.Kind.SPD

var _def: GatesDef


func before_all() -> void:
	_def = SimTestKit.registry().gates


func _army(total: int = 100, atk: float = 0.0) -> GateValues.Army:
	var army := GateValues.Army.new()
	army.total_soldiers = total
	army.atk_bonus = atk
	return army


## Every value of the ladder, lowest first.
func _values(ladder: GateValues.Ladder) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in ladder.levels:
		out.append(ladder.base + k * ladder.step)
	return out


func test_the_smallest_useful_multiplier_adds_a_soldier() -> void:
	# x1.2 on 3 soldiers floors back to 3: the gate would do nothing.
	var m := GateValues.min_multiply(_def, _army(3))
	assert_almost_eq(m, 1.4, 1e-5)
	assert_gte(floori(3 * m + 1e-6), 4)
	assert_almost_eq(GateValues.min_multiply(_def, _army(100)), 1.1, 1e-5)
	assert_almost_eq(GateValues.min_multiply(_def, _army(5000)), 1.1, 1e-5, "capped army")


func test_room_under_a_cap() -> void:
	assert_almost_eq(GateValues.remaining_cap(_def, ATK, _army(10, 3.0)), 1.0, 1e-5)
	assert_true(GateValues.has_room(_def, ATK, _army(10, 3.95)))
	assert_false(GateValues.has_room(_def, ATK, _army(10, 3.96)))
	assert_eq(GateValues.remaining_cap(_def, COUNT, _army()), INF)


func test_a_ladder_moves_one_rounding_unit_per_level() -> void:
	var ladder := GateValues.Ladder.new()
	assert_true(GateValues.ladder_between(_def, MULT, 1.1, 1.2, ladder))
	assert_almost_eq(ladder.base, 1.1, 1e-5)
	assert_almost_eq(ladder.step, 0.1, 1e-5)
	assert_eq(ladder.levels, 2)
	assert_true(GateValues.ladder_between(_def, COUNT, 3.0, 17.0, ladder))
	assert_eq([ladder.base, ladder.step, ladder.levels], [3.0, 1.0, 15])


func test_a_negative_start_count_ladder_crosses_zero_one_soldier_at_a_time() -> void:
	var ladder := GateValues.Ladder.new()
	assert_true(GateValues.ladder_between(_def, COUNT, -3.0, 17.0, ladder))
	assert_eq([ladder.base, ladder.step, ladder.levels], [-3.0, 1.0, 21])
	assert_true(_values(ladder).has(0.0))


func test_a_wide_range_widens_the_step_to_a_round_multiple_of_max_levels() -> void:
	# -177 to +217 is 395 levels at one soldier each, over the 100 cap.
	var ladder := GateValues.Ladder.new()
	assert_true(GateValues.ladder_between(_def, COUNT, -177.0, 217.0, ladder))
	assert_eq(ladder.step, 4.0, "ceil(394 / 99) soldiers")
	assert_lte(ladder.levels, _def.growth_max_levels)
	var top := ladder.base + (ladder.levels - 1) * ladder.step
	assert_lte(top, 217.0)
	assert_gt(top, 217.0 - ladder.step, "the top is the last step that fits under the end")


func test_the_widened_step_of_a_multiplier_is_a_multiple_of_its_round() -> void:
	var def := SimTestKit.registry({"gates.growth.max_levels": 5}).gates
	var ladder := GateValues.Ladder.new()
	# x1.1 to x1.6 is 6 levels; 5 are allowed, so the step becomes ceil(0.5 / 4 / 0.1) x 0.1.
	assert_true(GateValues.ladder_between(def, MULT, 1.1, 1.6, ladder))
	assert_almost_eq(ladder.step, 0.2, 1e-5)
	assert_eq(ladder.levels, 3)


func test_a_ladder_without_two_levels_is_refused() -> void:
	var ladder := GateValues.Ladder.new()
	assert_false(GateValues.ladder_between(_def, ATK, 0.4, 0.42, ladder))
	assert_false(GateValues.ladder_between(_def, COUNT, 5.0, 5.0, ladder))
	assert_true(GateValues.ladder_between(_def, SPD, 0.4, 0.45, ladder))
