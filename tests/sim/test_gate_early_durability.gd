extends GutTest
## The early growth gates of the shipped level (P4-A4.5, D31, GAME_BALANCE.md section 18): the
## growth_power points for gates passing at 5, 10, 15 and 20 s are 0.7, 0.7, 0.7 and 0.75 of
## v0.1.5's, later points unchanged, so a gate's durability depends on when it reaches the squad
## and on nothing the player does. Real data against the v0.1.5 curve kept here as the baseline.

const V015_POWER: PackedFloat32Array = [30, 384, 1056, 2160, 7200, 10800, 28416, 41472, 46080]
## Seconds from the spawn line to the squad in the shipped arena (40 m at 5 m/s).
const TRAVEL := 8.0
const GROWTH_KINDS: Array[int] = [
	GateEffect.Kind.COUNT, GateEffect.Kind.MULTIPLY, GateEffect.Kind.DIVIDE
]


func _registry(v015: bool) -> DataRegistry:
	var reg := DataRegistry.load_dir()
	if v015:
		reg.levels[0].growth_power_value = V015_POWER
	return reg


func _state(v015: bool, run_seed: int = 1, soldiers: int = 20) -> SimState:
	var config := RunConfig.new(run_seed, RunConfig.Mode.BATTLE, soldiers - 1)
	return SimTestKit.state(SimWorld.new(config, _registry(v015)))


## Whole durability of a growth gate spawned so that it passes the squad at `passing` seconds.
func _durability(st: SimState, passing: float) -> float:
	st.level_time = passing - TRAVEL
	return GateRowSim.full_durability(st)


func _ratio(passing: float) -> float:
	return _durability(_state(false), passing) / _durability(_state(true), passing)


func test_the_curve_changes_only_the_four_early_points() -> void:
	var level := _registry(false).levels[0]
	assert_eq(level.growth_power_at_seconds, PackedFloat32Array([0, 5, 10, 15, 20, 25, 30, 35, 40]))
	var expected := V015_POWER.duplicate()
	expected[1] = 269
	expected[2] = 739
	expected[3] = 1512
	expected[4] = 5400
	assert_eq(level.growth_power_value, expected)


func test_the_shipped_row_passes_eight_seconds_after_it_spawns() -> void:
	var st := _state(false)
	var b := st.battle
	assert_almost_eq(-b.spawn_z / b.scroll_speed, TRAVEL, 1e-6)
	var g := st.registry.gates
	var window: float = st.unit_range[b.squad_unit] / b.scroll_speed
	assert_almost_eq(window, 3.6, 1e-4, "18 m of range at 5 m/s")
	var share := g.growth_hit_rate * g.growth_fill_share * g.growth_durability_scale
	for spawned: float in [0.0, 2.0, 7.0, 12.0, 30.0]:
		st.level_time = spawned
		var power := st.level.growth_power(spawned + TRAVEL)
		assert_almost_eq(GateRowSim.full_durability(st), power * window * share, power * 1e-5)


func test_durability_against_v015_by_passing_time() -> void:
	# The first gate row spawns at 0 s and passes at 8 s; points are joined on a log scale.
	for passing: float in [8.0, 10.0, 12.5, 15.0]:
		assert_almost_eq(_ratio(passing), 0.7, 1e-3, "passing at %.1f s" % passing)
	assert_almost_eq(_ratio(17.5), sqrt(0.7 * 0.75), 1e-4)
	assert_almost_eq(_ratio(17.5), 0.725, 1e-3)
	assert_almost_eq(_ratio(20.0), 0.75, 1e-6)
	assert_almost_eq(_ratio(22.5), sqrt(0.75), 1e-4)
	assert_almost_eq(_ratio(22.5), 0.866, 1e-3)


func test_each_side_of_the_15_20_and_25_second_points() -> void:
	var eps := 0.01
	assert_almost_eq(_ratio(15.0 - eps), 0.7, 1e-3)
	assert_almost_eq(_ratio(15.0), 0.7, 1e-6)
	assert_almost_eq(_ratio(15.0 + eps), 0.7 * pow(0.75 / 0.7, eps / 5.0), 1e-5)
	assert_almost_eq(_ratio(20.0 - eps), 0.75 * pow(0.7 / 0.75, eps / 5.0), 1e-5)
	assert_almost_eq(_ratio(20.0 + eps), 0.75 * pow(1.0 / 0.75, eps / 5.0), 1e-5)
	assert_almost_eq(_ratio(25.0 - eps), pow(0.75, eps / 5.0), 1e-5)
	assert_lt(_ratio(25.0 - eps), 1.0)


func test_gates_passing_from_25_seconds_on_cost_exactly_what_they_did() -> void:
	var now := _state(false)
	var then := _state(true)
	for passing: float in [25.0, 25.01, 27.5, 30.0, 35.0, 40.0, 43.0, 51.0]:
		assert_eq(
			_durability(now, passing), _durability(then, passing), "passing at %.2f" % passing
		)


func test_the_weapon_and_the_army_do_not_enter() -> void:
	var base := _durability(_state(false), 12.0)
	for tier in 4:
		var st := _state(false, 1, 20 + 60 * tier)
		st.weapon_tier = tier
		assert_eq(_durability(st, 12.0), base, "weapon tier %d" % tier)


## Rows drawn from the same seed and army under both curves, at several spawn times.
func test_every_growth_gate_keeps_its_numbers_and_only_its_durability_changes() -> void:
	var seen := {}
	for run_seed in range(1, 41):
		for spawned: float in [0.0, 4.0, 9.0, 14.0, 20.0]:
			var now := _state(false, run_seed, 40)
			var then := _state(true, run_seed, 40)
			for st: SimState in [now, then]:
				st.level_time = spawned
				GateRowSim.spawn_row(st)
			var a := now.gates
			var b := then.gates
			assert_eq(a.count, b.count)
			for name: String in ["effect", "unit", "x_min", "x_max", "base", "step", "levels"]:
				assert_eq(a.get(name), b.get(name), "%s, seed %d" % [name, run_seed])
			assert_eq(a.seal_hp, b.seal_hp, "a seal is priced by fire power, not by the curve")
			assert_eq(GateGold.beats_safe(now), GateGold.beats_safe(then), "gold frame at spawn")
			var ratio := _ratio(spawned + TRAVEL)
			for i in a.count:
				if a.levels[i] > 1:
					seen[a.effect[i]] = true
					assert_almost_eq(a.level_hp[i] / b.level_hp[i], ratio, 1e-4)
					GateSim.feed(now, i, 1e12)
					GateSim.feed(then, i, 1e12)
			assert_eq(GateGold.beats_safe(now), GateGold.beats_safe(then), "gold frame at the top")
	for kind in GROWTH_KINDS:
		assert_true(seen.has(kind), "a growth gate of kind %d was drawn" % kind)


func test_one_big_hit_crosses_levels_keeps_the_rest_and_stops_at_the_top() -> void:
	var st := _state(false, 3, 40)
	st.level_time = 2.0
	var i := -1
	while i < 0:
		GateRowSim.spawn_row(st)
		for k in st.gates.count:
			if st.gates.levels[k] > 3 and st.gates.base[k] < 0.0:
				i = k
	var g := st.gates
	var hp := g.level_hp[i]
	GateSim.feed(st, i, 2.5 * hp)
	assert_eq(g.level[i], 2)
	assert_almost_eq(g.damage[i], 0.5 * hp, hp * 1e-4, "the rest waits for the next hit")
	assert_almost_eq(g.value(i), g.base[i] + 2.0 * g.step[i], 1e-4)
	GateSim.feed(st, i, 1000.0 * hp)
	assert_eq(g.level[i], g.levels[i] - 1, "the top")
	assert_eq(g.damage[i], 0.0, "nothing is kept past the top")
	assert_false(g.can_grow(i))
