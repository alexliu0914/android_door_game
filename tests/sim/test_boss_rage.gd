extends GutTest
## The boss's three health phases and the time pressure (P4-A2, ARCHITECTURE.md 4.15): 激怒 below
## half, 狂暴 below a quarter; one blow across both thresholds reports only the last phase; the
## time pressure and the full enrage are announced once a fight; the debug commands go through the
## ordinary paths; a new run starts calm. Test boss: test_boss_smash's, with a third phase that
## repeats the second and the enrage at 20 s + 6 s.


func _world(extra: int = 10) -> SimWorld:
	var o := load("res://tests/sim/test_boss_smash.gd").overrides() as Dictionary
	var three := {}
	for key: String in o:
		three[key] = o[key]
	var b := "bosses.bosses.0."
	three[b + "phase_thresholds"] = [0.5, 0.25]
	var docs := SimTestKit.docs()["bosses"]["bosses"][0] as Dictionary
	var phases: Array = docs["phases"].duplicate(true)
	phases.append(phases[1].duplicate())
	three[b + "phases"] = phases
	for block: String in ["motion", "jump", "smash"]:
		var d := (three[b + block] as Dictionary).duplicate(true)
		var p: Array = d["phases"]
		p.append(p[1].duplicate())
		three[b + block] = d
	three[b + "enrage"] = {
		"after": 20.0, "ramp": 6.0, "cooldown": 0.5, "telegraph": 0.8, "strip_width": 9.0
	}
	var w := SimTestKit.world(three, RunConfig.Mode.BATTLE, 1, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _events(w: SimWorld, kind: SimEventBuffer.Kind) -> PackedInt32Array:
	var ev := SimTestKit.drain(w)
	var out := PackedInt32Array()
	for i in ev.count:
		if ev.kind[i] == kind:
			out.append(ev.ival[i])
	return out


func test_three_health_phases() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	assert_eq(w.boss.phase_count, 3)
	SimTestKit.drain(w)
	BossSim.damage(st, st.boss_max_hp * 0.55, 0.0, 0.0)
	assert_eq(w.boss.phase, 1, "激怒 below half")
	assert_eq(_events(w, SimEventBuffer.Kind.BOSS_PHASE_CHANGED), PackedInt32Array([1]))
	BossSim.damage(st, st.boss_max_hp * 0.25, 0.0, 0.0)
	assert_eq(w.boss.phase, 2, "狂暴 below a quarter")
	assert_eq(_events(w, SimEventBuffer.Kind.BOSS_PHASE_CHANGED), PackedInt32Array([2]))


func test_one_blow_across_both_thresholds_reports_only_the_last_phase() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	SimTestKit.drain(w)
	BossSim.damage(st, st.boss_max_hp * 0.8, 0.0, 0.0)
	assert_eq(w.boss.phase, 2)
	assert_eq(_events(w, SimEventBuffer.Kind.BOSS_PHASE_CHANGED), PackedInt32Array([2]))


func test_the_time_pressure_and_the_full_enrage_are_announced_once() -> void:
	var w := _world()
	var guarded := SimTestKit.input(0.0, 0, true)
	var alerts := PackedInt32Array()
	for k in SimTestKit.seconds(30.0):
		w.step(guarded)
		alerts.append_array(_events(w, SimEventBuffer.Kind.BOSS_ENRAGED))
		if absf(w.boss.fight_seconds - 19.9) < 0.01:
			assert_eq(alerts.size(), 0, "nothing before 20 s")
	assert_eq(alerts, PackedInt32Array([BossSim.Alert.PRESSURE, BossSim.Alert.FULL]))


func test_nothing_lane_wide_before_the_full_enrage() -> void:
	var w := _world(30)
	var guarded := SimTestKit.input(0.0, 0, true)
	var seen := 0
	for k in SimTestKit.seconds(26.0):
		w.step(guarded)
		if w.boss.attacks != seen:
			seen = w.boss.attacks
			if w.boss.fight_seconds < 24.0:
				assert_lt(w.boss.strip_width, 9.0, "no lane-wide strip before 24 s")
	assert_gt(seen, 4)


func test_the_debug_commands() -> void:
	var w := _world()
	var input := SimTestKit.input(0.0, 0, true)
	input.boss_phase_to = 2
	w.step(input)
	assert_eq(w.boss.phase, 2)
	assert_almost_eq(w.boss.hp, w.boss.max_hp * 0.25, w.boss.max_hp * 1e-4)
	assert_eq(_events(w, SimEventBuffer.Kind.BOSS_PHASE_CHANGED), PackedInt32Array([2]))
	input = SimTestKit.input(0.0, 0, true)
	input.boss_time_to = 26.0
	w.step(input)
	assert_true(w.boss.fully_enraged)
	input.boss_time_to = 1.0
	w.step(input)
	assert_gt(w.boss.fight_seconds, 26.0, "never backwards")


func test_a_new_run_starts_calm() -> void:
	var w := _world()
	var input := SimTestKit.input(0.0, 0, true)
	input.boss_time_to = 30.0
	w.step(input)
	assert_ne(SimTestKit.state(w).boss_alerts, 0)
	var again := _world()
	var st := SimTestKit.state(again)
	assert_eq(st.boss_alerts, 0)
	assert_eq(st.boss_expected_loss, 0)
	assert_eq(again.boss.phase, 0)
	assert_false(again.boss.enraged)
