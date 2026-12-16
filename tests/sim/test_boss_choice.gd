extends GutTest
## Which attack the boss picks (P4-A, ARCHITECTURE.md 4.13, D25): never the same twice in a row,
## the first drawn from the boss's own random stream, only the lane-wide charge once fully enraged,
## one warning at a time, and nothing the warning shows changes once it is up. The same seed
## always gives the same fight; the boss's draws leave everything before the fight alone.
## Test boss (SimTestKit.boss_moves): enrage after 10 s over a 10 s ramp, so fully enraged at 20 s.

const KIND := BossAttack.Kind
const STATE := BossSim.State
const WARNINGS: Array[SimEventBuffer.Kind] = [
	SimEventBuffer.Kind.BOSS_TELEGRAPH, SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH
]
const LANDINGS: Array[SimEventBuffer.Kind] = [
	SimEventBuffer.Kind.BOSS_CHARGE_HIT, SimEventBuffer.Kind.BOSS_JUMP_LANDED
]

var _guarded := SimTestKit.input(0.0, 0, true)


func before_each() -> void:
	_guarded = SimTestKit.input(0.0, 0, true)


func _world(run_seed: int = 1, overrides: Dictionary = {}) -> SimWorld:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o.merge(overrides, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, run_seed, 5)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


## Warnings (as BossAttack.Kind) over `seconds`, and the fight time each came at.
func _attacks(w: SimWorld, seconds: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for k in SimTestKit.seconds(seconds):
		w.step(_guarded)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			var kind := WARNINGS.find(ev.kind[i])
			if kind >= 0:
				out.append(Vector2(kind, w.boss.fight_seconds))
	return out


func test_it_never_repeats_an_attack_before_the_full_enrage() -> void:
	var attacks := _attacks(_world(), 19.5)
	assert_gt(attacks.size(), 3)
	assert_ne(attacks[0].x, attacks[1].x, "the first two are one charge and one jump")
	for k in range(1, attacks.size()):
		assert_ne(attacks[k].x, attacks[k - 1].x, "attack %d repeats" % k)


func test_the_first_attack_depends_on_the_seed() -> void:
	var firsts := {}
	for run_seed in range(1, 21):
		var attacks := _attacks(_world(run_seed), 4.0)
		firsts[int(attacks[0].x)] = true
	assert_eq(firsts.size(), 2, "both kinds open some fights")


func test_fully_enraged_it_only_charges() -> void:
	var attacks := _attacks(_world(), 40.0)
	var late := 0
	for a in attacks:
		if a.y >= 20.0:
			late += 1
			assert_eq(int(a.x), KIND.CHARGE, "at %.1f s" % a.y)
	assert_gt(late, 3)


func test_while_the_enrage_ramps_up_jumps_stay_dodgeable() -> void:
	var w := _world()
	var seen := 0
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		var ev := SimTestKit.drain(w)
		var i := ev.count - 1
		while i >= 0 and ev.kind[i] != SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH:
			i -= 1
		if i >= 0 and w.boss.fight_seconds > 10.5:
			seen += 1
			assert_almost_eq(w.boss.jump_radius, 1.8, 1e-5, "the circle does not widen")
			assert_between(ev.value[i], 0.8, 1.3 - 1e-3, "warning shortens, never below 0.8 s")
	assert_gt(seen, 0)


func test_the_enrage_does_not_change_a_warning_already_shown() -> void:
	var w := _world(1, {"bosses.bosses.0.enrage.strip_width": 9.0})
	var force := SimTestKit.input(0.0, 0, true)
	force.boss_attack = BossAttack.Force.JUMP
	while w.boss.state != STATE.TELEGRAPH:
		w.step(force)
	var left := w.boss.telegraph_left
	SimTestKit.state(w).boss_time = 30.0
	w.step(_guarded)
	assert_eq(w.boss.attack_kind, KIND.JUMP, "still the warned jump")
	assert_almost_eq(w.boss.jump_radius, 1.8, 1e-5)
	assert_almost_eq(w.boss.telegraph_left, left - SimState.DT, 1e-5)
	var landed := 0
	for k in SimTestKit.seconds(3.0):
		w.step(_guarded)
		landed += SimTestKit.drain(w).count_of(SimEventBuffer.Kind.BOSS_JUMP_LANDED)
	assert_eq(landed, 1)


func test_warnings_never_overlap() -> void:
	var w := _world()
	var open := false
	var warnings := 0
	for k in SimTestKit.seconds(40.0):
		w.step(_guarded)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			if WARNINGS.has(ev.kind[i]):
				assert_false(open, "a second warning before the first landed")
				open = true
				warnings += 1
			elif LANDINGS.has(ev.kind[i]):
				open = false
	assert_gt(warnings, 6)


func test_the_debug_command_forces_one_kind() -> void:
	for force in [BossAttack.Force.CHARGE, BossAttack.Force.JUMP]:
		var w := _world()
		_guarded.boss_attack = force
		var attacks := _attacks(w, 30.0)
		assert_gt(attacks.size(), 4)
		for a in attacks:
			assert_eq(int(a.x), KIND.CHARGE if force == BossAttack.Force.CHARGE else KIND.JUMP)


func test_a_boss_without_a_jump_only_charges() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 1, 5)
	var skip := SimInput.new()
	skip.skip_to_boss = true
	w.step(skip)
	for a in _attacks(w, 15.0):
		assert_eq(int(a.x), KIND.CHARGE)


func test_the_same_seed_gives_the_same_fight() -> void:
	var a := _world(7)
	var b := _world(7)
	for k in SimTestKit.seconds(30.0):
		a.step(_guarded)
		b.step(_guarded)
		if k % 60 == 0:
			assert_eq(a.state_hash(), b.state_hash(), "step %d" % k)


func test_different_seeds_move_the_boss_differently() -> void:
	var paths := {}
	for run_seed in range(1, 6):
		var w := _world(run_seed)
		var path := ""
		for k in SimTestKit.seconds(8.0):
			w.step(_guarded)
			if k % 60 == 0:
				path += "%.2f," % w.boss.x
		paths[path] = true
	assert_eq(paths.size(), 5)


func test_nothing_before_the_fight_draws_from_the_boss_stream() -> void:
	var reg := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(42, RunConfig.Mode.BATTLE, 0, "level_1"), reg)
	SimTestKit.run(w, SimTestKit.seconds(30.0), SimTestKit.input(0.0, 0, true))
	var st := SimTestKit.state(w)
	assert_false(st.boss_started)
	var fresh := SimRng.new(42)
	assert_eq(st.rng.stream_state(SimRng.Stream.BOSS), fresh.stream_state(SimRng.Stream.BOSS))


func test_the_boss_stream_leaves_the_other_streams_alone() -> void:
	var a := SimRng.new(42)
	var b := SimRng.new(42)
	for k in 100:
		b.next_float(SimRng.Stream.BOSS)
	for stream in SimRng.STREAM_COUNT:
		if stream != SimRng.Stream.BOSS:
			assert_eq(a.stream_state(stream), b.stream_state(stream))


func test_a_new_run_starts_the_boss_afresh() -> void:
	var first := _world(3)
	SimTestKit.run(first, SimTestKit.seconds(25.0), _guarded)
	var again := _world(3)
	assert_eq(again.boss.attacks, 0)
	assert_eq(again.boss.attack_kind, -1)
	assert_false(again.boss.attacking)
	var replay := _world(3)
	SimTestKit.run(replay, SimTestKit.seconds(25.0), _guarded)
	assert_eq(replay.state_hash(), first.state_hash(), "a replayed fight matches the first")


func test_every_charge_lands_even_when_the_boss_never_backs_off() -> void:
	# Review finding: under the debug hold the boss stayed where its last attack ended (inside the
	# army), so later charges never crossed the front and hit nobody. Now it backs out to its start
	# line while it warns.
	for force in [BossAttack.Force.CHARGE, BossAttack.Force.AUTO]:
		var w := _world()
		_guarded.boss_attack = force
		_guarded.boss_hold = true
		var charges := 0
		var hits := 0
		for k in SimTestKit.seconds(30.0):
			w.step(_guarded)
			var ev := SimTestKit.drain(w)
			charges += ev.count_of(SimEventBuffer.Kind.BOSS_TELEGRAPH)
			hits += ev.count_of(SimEventBuffer.Kind.BOSS_CHARGE_HIT)
		assert_gt(charges, 3)
		assert_almost_eq(
			hits, charges, 1, "force %d: every charge but one still running lands" % force
		)
