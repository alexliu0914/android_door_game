extends GutTest
## Positive multiplier gates count at most a full field (P4-A1.5, ARCHITECTURE.md 4.14, D26): the
## gain is floor(min(total, SoldierStore.CAPACITY) x (m - 1)), shared between unit types by the
## largest remainder, so a big reserve no longer compounds and the split never exceeds the gain.

const RIFLE := 0
const GUARD := 1
const HEAVY := 2


func test_multiply_shares_its_gain_between_types_by_the_largest_remainder() -> void:
	# P4-A1.5: 8 soldiers x 1.5 gain 4, shared 3 : 5 -> 1.5 and 2.5; the floors give 1 and 2, and the
	# last soldier goes to the larger fraction, a tie here, so to the lower type.
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	ArmyOps.add_soldiers(s, RIFLE, 3)
	ArmyOps.add_soldiers(s, GUARD, 5)
	ArmyOps.multiply(s, 1.5)
	var totals := ArmyOps.reserve_by_type_totals(s)
	assert_eq(totals, PackedInt32Array([5, 7, 0, 0]))


func test_multiply_counts_at_most_a_full_field() -> void:
	# P4-A1.5: x1.2 on 1003 soldiers adds 0.2 x 300 = 60, not 200; they wait in the reserve.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 1002)
	ArmyOps.multiply(SimTestKit.state(w), 1.2)
	assert_eq(w.soldier_total, 1063)
	assert_eq([w.soldier_count, w.reserve_count], [300, 763])


func test_the_gain_of_a_mixed_army_never_exceeds_the_capped_total() -> void:
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	for type in 4:
		ArmyOps.add_soldiers(s, type, 251)
	var before := ArmyOps.total_soldiers(s)
	ArmyOps.multiply(s, 1.3)
	assert_eq(ArmyOps.total_soldiers(s) - before, 90, "floor(300 x 0.3), however it splits")


func test_multiply_gain_is_nothing_at_or_below_one() -> void:
	assert_eq(ArmyOps.multiply_gain(500, 1.0), 0)
	assert_eq(ArmyOps.multiply_gain(500, 0.5), 0, "dividing is not a negative multiply")
	assert_eq(ArmyOps.multiply_gain(50, 1.2), 10)


func test_what_a_gate_label_promises_is_what_passing_it_gives() -> void:
	# P4-A1.5: gate_gain (the label's soldiers) equals the head count change when passed.
	var cases := [
		[GateEffect.Kind.MULTIPLY, 1.2, 1002],
		[GateEffect.Kind.MULTIPLY, 1.3, 40],
		# float32 stores 1.3 as 1.29999995: the label must snap it like passing the gate does.
		[GateEffect.Kind.MULTIPLY, 1.3, 99],
		[GateEffect.Kind.MULTIPLY, 1.8, 99],
		[GateEffect.Kind.COUNT, 7.0, 10],
		[GateEffect.Kind.DIVIDE, -1.0, 30],
	]
	for case in cases:
		var w := SimTestKit.world(
			{"battle.arena.scroll_speed": 5.0}, RunConfig.Mode.BATTLE, 1, case[2]
		)
		SimTestKit.put_gate(w, case[0], case[1], -0.05)
		var promised := w.gate_gain[0]
		var before := w.soldier_total
		w.step(SimInput.new())
		assert_eq(w.gate_count, 0, "passed")
		assert_eq(
			float(w.soldier_total - before), promised, "kind %d value %s" % [case[0], case[1]]
		)
