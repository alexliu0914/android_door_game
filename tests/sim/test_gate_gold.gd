extends GutTest
## The gold frame read live (D30, ARCHITECTURE.md 4.14): a growth gate is gold only while what it
## gives now is strictly more than what the row's best comparable safe gate gives now. The cases
## are the ones the v0.1.5 recording and the read-only report found (seed 483567168).

const COUNT := GateEffect.Kind.COUNT
const MULTIPLY := GateEffect.Kind.MULTIPLY
const UNIT := GateEffect.Kind.UNIT
const ATK := GateEffect.Kind.ATK
const ROW := 7
## Test scatter: power_cost 2 (tests/sim/fixtures/test_data/units.json).
const SCATTER := 3


func _world(total: int) -> SimWorld:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, total - 1)
	assert_eq(w.soldier_total, total)
	assert_eq(w.gate_count, 0, "no row was made before the test puts its own")
	return w


## A full growth soldier gate showing `top`, in row `row`.
func _full_growth(w: SimWorld, top: float, row: int = ROW) -> int:
	var i := SimTestKit.put_growth_gate(
		w, COUNT, top - 4.0, 1.0, 5, 10.0, 0.0, Vector2(0, 4.5), row
	)
	SimTestKit.state(w).gates.level[i] = 4
	assert_eq(w.gate_gain[i], top, "the gate is full")
	return i


func _gold(w: SimWorld, i: int) -> bool:
	return w.gate_beats_safe[i] == 1


func _resize(w: SimWorld, total: int) -> void:
	var st := SimTestKit.state(w)
	var now := ArmyOps.total_soldiers(st)
	if total > now:
		ArmyOps.add_soldiers(st, st.battle.squad_unit, total - now)
	else:
		ArmyOps.remove_soldiers(st, now - total)
	assert_eq(w.soldier_total, total)


func test_a_full_plus_3_beside_x12_of_5_soldiers_is_gold() -> void:
	var w := _world(5)
	var mul := SimTestKit.put_gate(w, MULTIPLY, 1.2, 0.0, Vector2(-4.5, 0), ROW)
	var g := _full_growth(w, 3.0)
	assert_eq(w.gate_gain[mul], 1.0, "x1.2 of 5 soldiers gives 1")
	assert_true(_gold(w, g))


func test_the_frame_goes_out_when_the_multiply_outgrows_it_and_back_when_it_shrinks() -> void:
	var w := _world(5)
	var mul := SimTestKit.put_gate(w, MULTIPLY, 1.2, 0.0, Vector2(-4.5, 0), ROW)
	var g := _full_growth(w, 3.0)
	_resize(w, 43)
	assert_eq(w.gate_gain[mul], 8.0, "x1.2 of 43 soldiers gives 8")
	assert_false(_gold(w, g), "+3 is no longer the better gate")
	assert_true(is_nan(w.gate_compare_gain[g]), "the test gate has no spawn-time base")
	_resize(w, 10)
	assert_eq(w.gate_gain[mul], 2.0)
	assert_true(_gold(w, g), "after losses +3 beats +2 again")


func test_max_48_beside_x12_of_a_full_field() -> void:
	var w := _world(333)
	var mul := SimTestKit.put_gate(w, MULTIPLY, 1.2, 0.0, Vector2(-4.5, 0), ROW)
	var g := _full_growth(w, 48.0)
	assert_eq(w.soldier_count, SoldierStore.CAPACITY)
	assert_eq(w.gate_gain[mul], 60.0, "x1.2 counts the 300 on the field, not the reserve")
	assert_false(_gold(w, g), "MAX only says the gate is full, not that it is the better gate")
	_resize(w, 200)
	assert_eq(w.gate_gain[mul], 40.0)
	assert_true(_gold(w, g))


func test_a_tie_is_not_gold() -> void:
	var w := _world(50)
	SimTestKit.put_gate(w, COUNT, 20.0, 0.0, Vector2(-4.5, 0), ROW)
	var g := _full_growth(w, 20.0)
	assert_false(_gold(w, g), "equal gains")
	SimTestKit.state(w).gates.base[g] += 1.0
	assert_true(_gold(w, g), "one more soldier is strictly more")


func test_the_reserve_counts_for_a_soldier_gate_but_a_multiply_stops_at_the_field() -> void:
	var w := _world(400)
	var mul := SimTestKit.put_gate(w, MULTIPLY, 1.2, 0.0, Vector2(-4.5, -1.5), ROW)
	SimTestKit.put_gate(w, COUNT, 33.0, 0.0, Vector2(-1.5, 0), ROW)
	var g := _full_growth(w, 61.0)
	assert_gt(w.reserve_count, 0)
	assert_eq(w.gate_gain[mul], 60.0)
	assert_true(_gold(w, g), "61 beats the row's best, x1.2's 60")
	SimTestKit.state(w).gates.base[g] -= 1.0
	assert_false(_gold(w, g), "60 ties it")


func test_a_unit_gate_counts_in_basic_soldiers() -> void:
	var w := _world(50)
	var u := SimTestKit.put_gate(w, UNIT, 10.0, 0.0, Vector2(-4.5, 0), ROW, SCATTER)
	var g := _full_growth(w, 20.0)
	assert_eq(w.gate_gain[u], 10.0, "the label counts its own units")
	assert_false(_gold(w, g), "10 scatter (power cost 2) are 20 basic soldiers")
	SimTestKit.state(w).gates.base[g] += 1.0
	assert_true(_gold(w, g))


func test_a_sealed_gate_is_left_out_even_once_broken() -> void:
	var w := _world(50)
	var sealed := SimTestKit.put_gate(w, COUNT, 100.0, 0.0, Vector2(-4.5, 0), ROW)
	var st := SimTestKit.state(w)
	st.gates.seal_hp[sealed] = 30.0
	st.gates.seal_max[sealed] = 30.0
	var g := _full_growth(w, 3.0)
	assert_false(_gold(w, g), "nothing comparable stands beside it")
	SimTestKit.put_gate(w, COUNT, 2.0, 0.0, Vector2(-4.5, -3.0), ROW)
	assert_true(_gold(w, g), "only the unsealed +2 counts")
	st.gates.seal_hp[sealed] = 0.0
	assert_true(_gold(w, g), "a seal broken on the way still does not count")


func test_no_frame_without_a_comparable_safe_gate() -> void:
	var w := _world(50)
	var alone := _full_growth(w, 30.0, 1)
	SimTestKit.put_gate(w, ATK, 0.2, 0.0, Vector2(-4.5, 0), 2)
	var beside_bonus := _full_growth(w, 30.0, 2)
	SimTestKit.put_gate(w, COUNT, -10.0, 0.0, Vector2(-4.5, 0), 3)
	var beside_loss := _full_growth(w, 30.0, 3)
	assert_false(_gold(w, alone), "a lone gate")
	assert_false(_gold(w, beside_bonus), "a bonus gives no soldiers")
	assert_false(_gold(w, beside_loss), "a loss is no safe gate")


func test_only_the_gates_own_row_counts_and_plain_gates_are_never_gold() -> void:
	var w := _world(50)
	var other := SimTestKit.put_gate(w, COUNT, 90.0, 0.0, Vector2(-4.5, 0), ROW + 1)
	var safe := SimTestKit.put_gate(w, COUNT, 5.0, 0.0, Vector2(-4.5, 0), ROW)
	var g := _full_growth(w, 6.0)
	assert_true(_gold(w, g), "the +90 of the next row does not compare")
	assert_false(_gold(w, other))
	assert_false(_gold(w, safe))


func test_a_growth_gate_on_its_way_up_compares_what_it_shows_now() -> void:
	var w := _world(50)
	SimTestKit.put_gate(w, COUNT, 5.0, 0.0, Vector2(-4.5, 0), ROW)
	var g := SimTestKit.put_growth_gate(w, COUNT, -8.0, 4.0, 5, 10.0, 0.0, Vector2(0, 4.5), ROW)
	var st := SimTestKit.state(w)
	assert_false(_gold(w, g), "-8 now")
	st.gates.level[g] = 3
	assert_false(_gold(w, g), "+4 is still under +5")
	st.gates.level[g] = 4
	assert_true(_gold(w, g), "+8 beats it")
