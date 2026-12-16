extends GutTest
## Risk gates (P4-A1.5, ARCHITECTURE.md 4.14, D26): a soldier growth gate's top is its risk times
## the row's comparable safe gain B, measured in soldiers when the row is made; its start is set so
## it turns positive at positive_at of its climb, but never takes more than max_loss of the real
## head count. Rows with nothing comparable fall back to reference_safe x N and show no comparison.
## Test data: scale.floor 6; risks low 1.8 / 0.25, normal 2.0 / 0.33, high 2.5 / 0.4;
## reference_safe 0.25; max_loss 0.6.

const NAN_GAIN := "no comparable gain"


func _row(soldiers: int, gates: Array) -> Dictionary:
	var w := SimTestKit.world(
		{"gates.templates": [{"weight": 1, "gates": gates}]}, RunConfig.Mode.BATTLE, 1, soldiers - 1
	)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var g := st.gates
	for i in g.count:
		if g.levels[i] > 1:
			return {
				"start": g.base[i],
				"top": g.value(i) + (g.levels[i] - 1 - g.level[i]) * g.step[i],
				"compare": g.compare_gain[i],
				"world": w,
				"index": i,
			}
	return {}


func _risk(name: String, effect: String = "count") -> Dictionary:
	var spec := {"effect": effect, "risk": name}
	if effect == "divide":
		spec["start"] = -1
	return spec


func test_top_is_the_risk_times_the_safe_soldier_gate() -> void:
	# 40 soldiers: the safe gate gives 0.25 x 40 = 10.
	for case in [["low", 18.0], ["normal", 20.0], ["high", 25.0]]:
		var r := _row(40, [_risk(case[0]), {"effect": "count", "start": 0.25}])
		assert_almost_eq(r["top"], case[1], 1e-4, case[0])
		assert_almost_eq(r["compare"], 10.0, 1e-4)


func test_the_start_turns_positive_at_the_risks_point() -> void:
	# Normal: top 20, positive at 0.33 of the climb -> start -round(20 x 0.33 / 0.67) = -10.
	var r := _row(40, [_risk("normal"), {"effect": "count", "start": 0.25}])
	assert_almost_eq(r["start"], -10.0, 1e-4)
	var share: float = -r["start"] / (r["top"] - r["start"])
	assert_almost_eq(share, 0.33, 0.02)


func test_the_loss_never_exceeds_max_loss_of_the_real_head_count() -> void:
	# One soldier: B uses scale.floor 6 (0.25 x 6 rounds to 2), but the loss is capped by the one
	# real soldier, not by the floor: max(1, floor(0.6 x 1)) = 1. No more "-30 against 1 soldier".
	var r := _row(1, [_risk("high"), {"effect": "count", "start": 0.25}])
	assert_almost_eq(r["start"], -1.0, 1e-4)
	for soldiers in [3, 10, 40, 300]:
		var big := _row(soldiers, [_risk("high"), {"effect": "count", "start": 0.25}])
		assert_gte(big["start"], -maxf(1.0, floorf(0.6 * soldiers)), "%d soldiers" % soldiers)


func test_a_multiplier_compares_by_the_soldiers_it_adds() -> void:
	# 40 soldiers x 1.2 adds 8.
	var r := _row(40, [_risk("normal"), {"effect": "multiply", "start": 1.2}])
	assert_almost_eq(r["compare"], 8.0, 1e-4)
	assert_almost_eq(r["top"], 16.0, 1e-4)


func test_a_unit_gate_compares_in_basic_soldiers_by_power_cost() -> void:
	# 0.25 x 40 / power cost 2 = 5 scatter soldiers, worth 10 basic soldiers.
	var unit := {"effect": "unit", "unit": "scatter", "start": 0.25}
	var r := _row(40, [_risk("normal"), unit])
	assert_almost_eq(r["compare"], 10.0, 1e-4)


func test_the_best_plain_gate_of_the_row_is_the_comparison() -> void:
	var gates := [_risk("normal"), {"effect": "count", "start": 0.25}]
	gates.append({"effect": "count", "start": 0.5})
	assert_almost_eq(_row(40, gates)["compare"], 20.0, 1e-4)


func test_rows_without_a_comparable_gate_use_the_reference_and_compare_nothing() -> void:
	# Bonuses, a second growth gate, a negative gate: none is a soldier gain to compare with.
	var rows := [
		[_risk("normal"), {"effect": "atk", "start": 0.3}],
		[_risk("normal"), {"effect": "count", "risk": "low"}],
		[_risk("normal"), {"effect": "count", "start": -0.5}],
	]
	for gates in rows:
		var r := _row(40, gates)
		assert_true(is_nan(r["compare"]), NAN_GAIN)
		# reference_safe 0.25 x 40 = 10, times the risk (the double-growth row may show either gate).
		assert_true(
			is_equal_approx(r["top"], 20.0) or is_equal_approx(r["top"], 18.0), str(r["top"])
		)


func test_a_lone_risk_gate_never_starts_below_zero() -> void:
	var r := _row(40, [_risk("high")])
	assert_gte(r["start"], 0.0, "a lone gate cannot be dodged")


func test_a_divide_risk_gate_keeps_its_halving_start() -> void:
	var r := _row(40, [_risk("normal", "divide"), {"effect": "count", "start": 0.25}])
	assert_almost_eq(r["start"], -1.0, 1e-4, "÷2")
	assert_almost_eq(r["top"], 20.0, 1e-4)


func test_a_multiply_growth_gate_keeps_its_template_top() -> void:
	var gates := [
		{"effect": "multiply", "start": 1.0, "top": 1.2}, {"effect": "count", "start": -0.5}
	]
	var r := _row(40, gates)
	assert_almost_eq(r["top"], 1.2, 1e-4)
	assert_true(is_nan(r["compare"]))


func test_the_comparison_is_fixed_when_the_row_is_made() -> void:
	var r := _row(40, [_risk("normal"), {"effect": "count", "start": 0.25}])
	var w: SimWorld = r["world"]
	ArmyOps.add_soldiers(SimTestKit.state(w), 0, 200)
	assert_almost_eq(w.gate_compare_gain[r["index"]], 10.0, 1e-4, "growth later does not move it")


func test_a_growth_gate_beside_a_sealed_gate_tops_above_the_seals_reward() -> void:
	# Phone video, seed 4076280281 (~27 s): sealed +89 beside a low-risk growth gate -16 -> MAX +74.
	# The seal's reward was left out of the base, so the growth gate could never beat it. Its base is
	# now the best soldier gain the row offers, the sealed gate's included; the gold comparison still
	# leaves the sealed gate out, since it pays nothing until broken.
	var sealed := {"effect": "count", "start": 1.2, "seal_seconds": 3.0}
	var r := _row(74, [_risk("low"), sealed])
	var seal_reward := roundf(1.2 * 74.0)
	assert_gt(r["top"], seal_reward, "the growth gate can beat the sealed gate")
	assert_almost_eq(r["top"], roundf(1.8 * seal_reward), 1e-4)
	assert_true(is_nan(r["compare"]), "no gold comparison against a sealed gate")
