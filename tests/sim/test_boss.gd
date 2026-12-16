extends GutTest
## The simplified boss (P3-3, GAME_DESIGN 7, GAME_BALANCE 7, ARCHITECTURE.md 4.10): it walks in,
## warns before every charge (at least 0.8 s), the charge only hurts soldiers in the warned strip
## and takes at most a quarter of the field, it changes phase at its threshold and its death wins.
## Test boss: 2 x 1 m, home z -10, 10 m/s in and out, phase 0 warns 1.0 s then charges at 20 m/s
## after 2 s of rest, phase 1 (below 50%) warns 0.8 s with a 3 m strip. Hit points 90 x 10 = 900.

const BOSS_STATE := BossSim.State


func _boss_world(extra_soldiers: int = 0, overrides: Dictionary = {}) -> SimWorld:
	var o := {"units.units.0.damage": 0}
	o.merge(overrides, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra_soldiers)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _until_state(w: SimWorld, state: int, input: SimInput = null, limit: int = 2000) -> int:
	var each := SimInput.new() if input == null else input
	for k in limit:
		if w.boss.state == state:
			return k
		w.step(each)
	return -1


func test_the_boss_appears_with_the_fight() -> void:
	var w := _boss_world()
	assert_true(w.boss.active)
	assert_eq(w.boss.max_hp, 900.0, "end_power x ttk")
	assert_eq(w.boss.hp, 900.0)
	assert_eq(w.boss.phase, 0)
	assert_eq(w.boss.phase_count, 2)
	assert_eq(w.boss.state, BOSS_STATE.ENTER)
	assert_almost_eq(w.boss.z, -30.0, 0.2, "enters from the spawn line")
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.BOSS_SPAWNED), 1)


func test_it_walks_to_its_home_and_rests() -> void:
	var w := _boss_world()
	var steps := _until_state(w, BOSS_STATE.REST)
	# 20 m at 10 m/s.
	assert_almost_eq(steps / 60.0, 2.0, 0.1)
	assert_almost_eq(w.boss.z, -10.0, 1e-4)


func test_every_charge_is_warned_at_the_squad_for_long_enough() -> void:
	var w := _boss_world()
	var input := SimTestKit.input(0.01)
	_until_state(w, BOSS_STATE.TELEGRAPH, input)
	var ev := SimTestKit.drain(w)
	var i := _find(ev, SimEventBuffer.Kind.BOSS_TELEGRAPH)
	assert_gte(i, 0)
	assert_gte(ev.value[i], 0.8, "GAME_DESIGN 7: warning of 0.8 s or more")
	assert_almost_eq(ev.x[i], w.squad_x, 0.02, "aimed where the squad stood")
	assert_almost_eq(w.boss.target_x, ev.x[i], 1e-5)
	var warned := _until_state(w, BOSS_STATE.CHARGE)
	assert_almost_eq(warned / 60.0, 1.0, 0.05)
	assert_almost_eq(w.boss.x, w.boss.target_x, 1e-4, "slid onto the line it warned")


func test_a_charge_takes_at_most_a_quarter_of_the_field_front_first() -> void:
	var w := _boss_world(11)
	_until_state(w, BOSS_STATE.RECOVER)
	var ev := SimTestKit.drain(w)
	var i := _find(ev, SimEventBuffer.Kind.BOSS_CHARGE_HIT)
	assert_gte(i, 0)
	assert_eq(ev.value[i], 3.0, "floor(12 x 0.25)")
	assert_eq(w.soldier_total, 9)


func test_a_charge_takes_at_least_one_soldier_from_a_small_army() -> void:
	# Otherwise a squad too small to lose a quarter and too weak to hurt the boss fights forever.
	var w := _boss_world(1)
	_until_state(w, BOSS_STATE.RECOVER)
	assert_eq(w.soldier_total, 1)


func test_leaving_the_warned_strip_avoids_the_charge() -> void:
	var w := _boss_world(3)
	_until_state(w, BOSS_STATE.TELEGRAPH)
	# The strip is 2 m wide around the squad; step 4 m aside within the warning.
	var dodge := SimTestKit.input(4.0 / 30.0)
	SimTestKit.run(w, 30, dodge)
	_until_state(w, BOSS_STATE.RECOVER)
	assert_eq(w.soldier_total, 4)


func test_invincible_soldiers_shrug_off_a_charge() -> void:
	var w := _boss_world(11)
	_until_state(w, BOSS_STATE.RECOVER, SimTestKit.input(0.0, 0, true))
	assert_eq(w.soldier_total, 12)


func test_after_a_charge_it_walks_home_while_it_rests() -> void:
	# P4-A: a boss without a motion block rests from the end of its recovery and walks home during
	# the rest (10 m/s over 11 m, well inside the 2 s rest), then warns from home.
	var w := _boss_world()
	var guarded := SimTestKit.input(0.0, 0, true)
	_until_state(w, BOSS_STATE.RECOVER, guarded)
	_until_state(w, BOSS_STATE.REST, guarded)
	# Its rest starts the step after the charge ended, already one 10 m/s step on the way home.
	assert_almost_eq(w.boss.z, 1.0 - 10.0 / 60.0, 1e-4, "rests from where the charge ended")
	_until_state(w, BOSS_STATE.TELEGRAPH, guarded)
	assert_almost_eq(w.boss.z, -10.0, 1e-4, "back home before the next warning")


func test_bullets_hit_the_boss() -> void:
	var w := _boss_world(0, {"units.units.0.damage": 10, "units.units.0.range": 30.0})
	_until_state(w, BOSS_STATE.REST)
	var hp := w.boss.hp
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(w.boss.hp, hp)
	assert_gt(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.OBJECT_HIT), 0)


func test_below_its_threshold_it_moves_to_the_next_phase() -> void:
	var w := _boss_world()
	var st := SimTestKit.state(w)
	BossSim.damage(st, 449.0, 0.0, -10.0)
	assert_eq(w.boss.phase, 0)
	BossSim.damage(st, 2.0, 0.0, -10.0)
	assert_eq(w.boss.phase, 1)
	var ev := SimTestKit.drain(w)
	var i := _find(ev, SimEventBuffer.Kind.BOSS_PHASE_CHANGED)
	assert_eq(ev.ival[i], 1)
	_until_state(w, BOSS_STATE.TELEGRAPH)
	ev = SimTestKit.drain(w)
	i = _find(ev, SimEventBuffer.Kind.BOSS_TELEGRAPH)
	assert_almost_eq(ev.value[i], 0.8, 1e-5, "phase 1 warns 0.8 s")
	assert_eq(w.boss.strip_width, 3.0)


func test_killing_the_boss_wins_the_run() -> void:
	var w := _boss_world()
	BossSim.damage(SimTestKit.state(w), 900.0, 0.0, -10.0)
	w.step(SimInput.new())
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_false(w.boss.active)
	var ev := SimTestKit.drain(w)
	var i := _find(ev, SimEventBuffer.Kind.RUN_ENDED)
	assert_eq(ev.ival[i], SimWorld.Phase.WON)
	var steps := w.step_index
	w.step(SimInput.new())
	assert_eq(w.step_index, steps, "a won run does not change")


func test_the_army_can_still_lose_during_the_boss_fight() -> void:
	var w := _boss_world(0, {"enemies.enemies.0.melee_dps": 1000.0})
	w.step(SimTestKit.input(0.0, 3))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.phase == SimWorld.Phase.LOST)
	assert_eq(w.phase, SimWorld.Phase.LOST)


func _find(ev: SimEventBuffer, kind: SimEventBuffer.Kind) -> int:
	for i in ev.count:
		if ev.kind[i] == kind:
			return i
	return -1


func test_an_attack_under_way_keeps_the_phase_it_was_warned_in() -> void:
	# ARCHITECTURE.md 4.10: the attack in progress finishes as warned; the new phase's numbers start
	# with the next warning. Phase 1 here charges twice as fast with a wider strip.
	var w := _boss_world(0, {"bosses.bosses.0.phases.1.charge_speed": 40.0})
	var guarded := SimTestKit.input(0.0, 0, true)
	_until_state(w, BOSS_STATE.TELEGRAPH, guarded)
	BossSim.damage(SimTestKit.state(w), 500.0, 0.0, -10.0)
	assert_eq(w.boss.phase, 1)
	assert_eq(w.boss.strip_width, 2.0, "the warned strip does not change mid-warning")
	_until_state(w, BOSS_STATE.CHARGE, guarded)
	w.step(guarded)
	var z0 := w.boss.z
	w.step(guarded)
	assert_almost_eq(w.boss.z - z0, 20.0 / 60.0, 1e-4, "still the warned phase's speed")
	assert_eq(w.boss.strip_width, 2.0)
	_until_state(w, BOSS_STATE.TELEGRAPH, guarded)
	assert_eq(w.boss.strip_width, 3.0, "the next attack uses the new phase")


## Seconds of the next rest and of the warning that follows it.
func _next_rest_and_warning(w: SimWorld, input: SimInput) -> Vector2:
	# A whole rest: from the end of an attack, not from wherever a rest already is.
	_until_state(w, BOSS_STATE.RECOVER, input, 4000)
	_until_state(w, BOSS_STATE.REST, input, 4000)
	SimTestKit.drain(w)
	var rest := _until_state(w, BOSS_STATE.TELEGRAPH, input) / 60.0
	var ev := SimTestKit.drain(w)
	return Vector2(rest, ev.value[_find(ev, SimEventBuffer.Kind.BOSS_TELEGRAPH)])


func test_the_boss_keeps_its_pace_before_it_enrages() -> void:
	# Test boss enrages after 10 s over a 10 s ramp, down to 0.5 s of rest and 0.8 s of warning.
	var w := _boss_world()
	var guarded := SimTestKit.input(0.0, 0, true)
	var first := _next_rest_and_warning(w, guarded)
	assert_almost_eq(first.x, 2.0, 0.05, "phase 0 rest")
	assert_almost_eq(first.y, 1.0, 1e-5, "phase 0 warning")
	assert_false(w.boss.enraged)


func test_a_long_fight_speeds_the_boss_up_to_its_enrage_pace() -> void:
	var w := _boss_world()
	var guarded := SimTestKit.input(0.0, 0, true)
	SimTestKit.run(w, SimTestKit.seconds(21.0), guarded)
	assert_true(w.boss.enraged)
	assert_gte(w.boss.fight_seconds, 21.0)
	var late := _next_rest_and_warning(w, guarded)
	assert_almost_eq(late.x, 0.5, 0.05, "rest shrinks to enrage.cooldown")
	assert_almost_eq(late.y, 0.8, 1e-5, "warning shrinks to enrage.telegraph, never below 0.8")


func test_halfway_through_the_ramp_the_pace_is_halfway() -> void:
	var w := _boss_world()
	var guarded := SimTestKit.input(0.0, 0, true)
	SimTestKit.run(w, SimTestKit.seconds(15.0), guarded)
	var mid := _next_rest_and_warning(w, guarded)
	assert_between(mid.y, 0.8, 1.0, "between the phase's warning and the enraged one")
	assert_lt(mid.y, 1.0)
