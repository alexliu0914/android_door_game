extends GutTest
## Seeded encounter schedule (D24, ARCHITECTURE.md 4.12): gate rows, barrel rows and spike traps
## drawn once per run from the SCHEDULE stream, within the level's rules.

const GATE := EncounterSchedule.Kind.GATE
const BARREL := EncounterSchedule.Kind.BARREL
const SPIKE := EncounterSchedule.Kind.SPIKE
const DEADLINE := 33.0


func _rules() -> EncounterDef:
	return (
		EncounterDef
		. from_dict(
			{
				"opening_barrel_at": -4.0,
				"first_at": 0.5,
				"gate_rows": {"min": 18, "max": 22},
				"barrel_rows": {"min": 12, "max": 16},
				"spikes": {"min": 3, "max": 5},
				"spike_after": 8.0,
				"gap": {"min": 0.6, "max": 1.4},
				"density_start": 1.2,
				"density_end": 0.8,
				"min_gap": 0.6,
				"barrel_gap": 0.8,
				"gate_gap": 1.2,
				"hazard_gap": 0.5,
				"max_run": 3,
			}
		)
	)


func _draw(run_seed: int, rules: EncounterDef = null) -> Array:
	var times := PackedFloat32Array()
	var kinds := PackedInt32Array()
	var rng := SimRng.new(run_seed)
	EncounterSchedule.draw(rules if rules != null else _rules(), DEADLINE, rng, times, kinds)
	return [times, kinds]


func _count(kinds: PackedInt32Array, kind: int) -> int:
	var n := 0
	for k in kinds:
		n += 1 if k == kind else 0
	return n


func test_the_same_seed_draws_the_same_schedule() -> void:
	assert_eq(_draw(7), _draw(7))


func test_different_seeds_draw_different_rhythms_and_orders() -> void:
	var orders := {}
	var counts := {}
	for run_seed in 40:
		var kinds: PackedInt32Array = _draw(run_seed)[1]
		orders[str(kinds)] = true
		counts[_count(kinds, GATE) * 100 + _count(kinds, BARREL)] = true
	assert_eq(orders.size(), 40, "every seed orders its rows differently")
	assert_gt(counts.size(), 8, "and the numbers of rows vary")


func test_counts_stay_within_the_rules_and_the_opening_barrel_row_comes_first() -> void:
	for run_seed in 50:
		var drawn := _draw(run_seed)
		var times: PackedFloat32Array = drawn[0]
		var kinds: PackedInt32Array = drawn[1]
		assert_between(_count(kinds, GATE), 18, 22)
		assert_between(_count(kinds, BARREL), 12, 16)
		assert_between(_count(kinds, SPIKE), 3, 5)
		assert_eq(kinds[0], BARREL)
		assert_almost_eq(times[0], -4.0, 1e-5)


func test_times_are_sorted_spaced_and_end_by_the_deadline() -> void:
	var rules := _rules()
	for run_seed in 50:
		var drawn := _draw(run_seed)
		var times: PackedFloat32Array = drawn[0]
		var kinds: PackedInt32Array = drawn[1]
		var last_row := -INF
		var last_kind := -1
		for i in times.size():
			if kinds[i] == SPIKE:
				continue
			if last_kind >= 0:
				var least := rules.min_gap
				if last_kind == BARREL:
					least = rules.barrel_gap
				elif last_kind == GATE and kinds[i] == GATE:
					least = rules.gate_gap
				assert_gt(times[i] - last_row, least - 1e-4, "seed %d row %d" % [run_seed, i])
			last_row = times[i]
			last_kind = kinds[i]
		assert_lt(last_row, DEADLINE + 1e-4)


func test_spike_traps_keep_clear_of_the_rows_around_them() -> void:
	var rules := _rules()
	for run_seed in 50:
		var drawn := _draw(run_seed)
		var times: PackedFloat32Array = drawn[0]
		var kinds: PackedInt32Array = drawn[1]
		for i in times.size():
			if kinds[i] != SPIKE:
				continue
			assert_gt(times[i], rules.spike_after - 1e-4)
			assert_ne(kinds[i - 1], SPIKE, "never two traps in a row")
			assert_gt(times[i] - times[i - 1], rules.hazard_gap - 1e-4)
			assert_gt(times[i + 1] - times[i], rules.hazard_gap - 1e-4)


func test_runs_of_one_kind_stay_within_max_run_and_are_not_a_fixed_alternation() -> void:
	var runs_of_two := 0
	for run_seed in 50:
		var kinds: PackedInt32Array = _draw(run_seed)[1]
		var run := 0
		var last := -1
		for k in kinds:
			if k == SPIKE:
				continue
			run = run + 1 if k == last else 1
			last = k
			assert_lte(run, 3, "seed %d" % run_seed)
			runs_of_two += 1 if run == 2 else 0
	assert_gt(runs_of_two, 50, "gate after gate and barrel after barrel do happen")


func test_the_schedule_opens_with_opening_barrels_barrel_rows() -> void:
	var rules := _rules()
	rules.opening_barrels = 2
	for run_seed in 20:
		var drawn := _draw(run_seed, rules)
		var kinds: PackedInt32Array = drawn[1]
		var times: PackedFloat32Array = drawn[0]
		assert_eq([kinds[0], kinds[1]], [BARREL, BARREL])
		assert_almost_eq(times[1], rules.first_at, 1e-5, "the second one at first_at")


func test_drawing_the_schedule_leaves_the_other_streams_alone() -> void:
	var drawn_rng := SimRng.new(5)
	var fresh := SimRng.new(5)
	EncounterSchedule.draw(_rules(), DEADLINE, drawn_rng, PackedFloat32Array(), PackedInt32Array())
	for stream in [
		SimRng.Stream.SPAWN, SimRng.Stream.ENEMY, SimRng.Stream.GATE, SimRng.Stream.CRIT
	]:
		assert_eq(drawn_rng.stream_state(stream), fresh.stream_state(stream))
	assert_ne(
		drawn_rng.stream_state(SimRng.Stream.SCHEDULE), fresh.stream_state(SimRng.Stream.SCHEDULE)
	)


func test_fixed_intervals_merge_in_the_old_release_order() -> void:
	var level := LevelDef.new()
	level.row_count = 2
	level.row_first_at = 1.0
	level.row_interval = 4.0
	level.barrel_count = 2
	level.barrel_first_at = 1.0
	level.barrel_interval = 2.0
	level.spike_count = 1
	level.spike_first_at = 3.0
	level.spike_interval = 1.0
	var times := PackedFloat32Array()
	var kinds := PackedInt32Array()
	EncounterSchedule.fixed(level, times, kinds)
	assert_eq(times, PackedFloat32Array([1.0, 1.0, 3.0, 3.0, 5.0]))
	assert_eq(kinds, PackedInt32Array([GATE, BARREL, BARREL, SPIKE, GATE]))
