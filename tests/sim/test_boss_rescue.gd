extends GutTest
## P4-A5 (D32, ARCHITECTURE.md 4.18): a field emptied in the boss fight gets one emergency
## reinforcement of up to 90 from the reserve; emptied again the run is lost, soldiers waiting or
## not. A boss that dies in the same step still wins.

const RESCUE := SimEventBuffer.Kind.BOSS_RESCUE
## A lane-wide charge and a trickle too slow to matter: the lone soldier stays alone until hit.
const LONE := {"bosses.bosses.0.phases.0.strip_width": 9.0, "battle.boss_refill.rate": 0.1}


func test_an_emptied_field_gets_ninety_from_the_reserve() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 90)
	assert_eq(w.reserve_count, 210)
	assert_eq(w.phase, SimWorld.Phase.BOSS)
	assert_true(w.boss.rescue_used)
	assert_eq(w.boss.rescue_size, 90)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(RESCUE), 1)
	assert_eq(ev.value[_find(ev, RESCUE)], 90.0)


func test_a_reserve_below_ninety_goes_in_whole() -> void:
	var w := BossRefillKit.fight(30, 40)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 40)
	assert_eq(w.reserve_count, 0)
	assert_eq(w.boss.rescue_size, 40)


func test_a_reserve_of_exactly_ninety_goes_in_whole() -> void:
	var w := BossRefillKit.fight(30, 90)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 90)
	assert_eq(w.reserve_count, 0)


func test_a_reserve_of_one_sends_its_one_soldier() -> void:
	var w := BossRefillKit.fight(30, 1)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 1)
	assert_eq(w.reserve_count, 0)
	assert_eq(w.phase, SimWorld.Phase.BOSS)


func test_no_reserve_loses_at_once_without_a_reinforcement() -> void:
	var w := BossRefillKit.fight(30, 0)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	assert_false(w.boss.rescue_used)
	assert_false(w.boss.front_wiped, "nobody was left waiting")
	assert_eq(SimTestKit.drain(w).count_of(RESCUE), 0)


func test_emptied_again_the_run_is_lost_with_soldiers_still_waiting() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	assert_eq(w.soldier_count, 0)
	assert_eq(w.reserve_count, 210, "the reserve is not spent a second time")
	assert_true(w.boss.front_wiped)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(RESCUE), 1, "only the first time")
	assert_eq(ev.count_of(SimEventBuffer.Kind.RUN_ENDED), 1)


func test_the_reinforcement_comes_once_even_after_a_full_recovery() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	# The trickle fills the field again; the reinforcement stays spent.
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 1200)
	assert_eq(w.soldier_count, 300)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)


func test_the_step_of_the_reinforcement_adds_nobody_else() -> void:
	# Refilling at full speed when the field empties: the step gives 90, not 90 plus the trickle.
	var fast := {"battle.boss_refill.wait": 0.0, "battle.boss_refill.rate": 60}
	var w := BossRefillKit.fight(30, 300, fast)
	BossRefillKit.run(w, 5)
	var reserve := w.reserve_count
	assert_lt(reserve, 300, "the trickle is running")
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 90)
	assert_eq(w.reserve_count, reserve - 90)


func test_the_wait_starts_again_after_the_reinforcement() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	assert_almost_eq(w.boss.refill_wait_left, 2.0, 1e-6)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL - 1)
	assert_eq(w.soldier_count, 90)
	BossRefillKit.run(w, 1)
	assert_eq(w.soldier_count, 91)
	assert_eq(w.soldier_total, 300, "30 fell, the other 300 are all still counted")


func test_a_boss_that_dies_in_the_same_step_still_wins_and_no_reinforcement_comes() -> void:
	var w := BossRefillKit.fight(30, 300)
	var s := SimTestKit.state(w)
	s.boss_hp = 0.0
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_false(w.boss.rescue_used)
	assert_eq(w.reserve_count, 300)


func test_a_boss_that_dies_as_the_field_empties_a_second_time_still_wins() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	SimTestKit.state(w).boss_hp = 0.0
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_false(w.boss.front_wiped)


func test_the_attack_that_emptied_the_field_does_not_touch_the_reinforcement() -> void:
	# A real charge on a real lone soldier: it falls, 90 arrive, and all 90 stand until the next
	# attack is warned.
	var w := BossRefillKit.fight(1, 300, LONE)
	var idle := SimInput.new()
	var steps := SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.rescue_used, 2000)
	assert_gt(steps, 0)
	assert_eq(w.soldier_count, 90)
	while w.boss.state != BossSim.State.REST:
		w.step(idle)
		assert_eq(w.soldier_count, 90, "the charge that is still running takes none of them")


func test_the_reinforcement_gives_no_shield_against_the_next_attack() -> void:
	var w := BossRefillKit.fight(1, 300, LONE)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.rescue_used, 2000)
	SimTestKit.drain(w)
	var steps := SimTestKit.run_until(
		w, func(x: SimWorld) -> bool: return x.soldier_count < 90, 2000
	)
	assert_gt(steps, 0)
	# floor(90 x 0.25) of the test boss's first phase.
	assert_eq(w.soldier_count, 68)


func test_the_boss_keeps_its_state_through_the_reinforcement() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.run(w, 200)
	var s := SimTestKit.state(w)
	var before := [s.boss_state, s.boss_hp, s.boss_phase, s.boss_attacks, s.boss_x, s.boss_z]
	var timer := s.boss_timer
	BossRefillKit.wipe(w)
	assert_eq([s.boss_state, s.boss_hp, s.boss_phase, s.boss_attacks, s.boss_x, s.boss_z], before)
	assert_almost_eq(s.boss_timer, timer - SimTestKit.DT, 1e-6, "one step on, not reset")


func test_before_the_boss_an_empty_field_with_a_reserve_is_impossible_and_unaffected() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var input := BossRefillKit.safe()
	input.army_field = 30
	input.army_reserve = 300
	w.step(input)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 30, "replaced at once, as always")
	assert_eq(w.reserve_count, 270)
	assert_false(w.boss.rescue_used)


func test_mixed_reserves_send_the_squad_unit_first() -> void:
	var w := BossRefillKit.fight(30, 50)
	var s := SimTestKit.state(w)
	s.reserve_by_type[1] = 100
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 90)
	assert_eq(s.reserve_by_type[0], 0)
	assert_eq(s.reserve_by_type[1], 60)
	var guards := 0
	for i in s.soldiers.count:
		guards += 1 if s.soldiers.type_id[i] == 1 else 0
	assert_eq(guards, 40)


func test_a_rescue_size_of_zero_in_the_data_means_an_empty_field_loses() -> void:
	var w := BossRefillKit.fight(30, 300, {"battle.boss_refill.rescue_max": 0})
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	assert_true(w.boss.front_wiped)


func _find(ev: SimEventBuffer, kind: int) -> int:
	for i in ev.count:
		if ev.kind[i] == kind:
			return i
	return -1


## The shipped numbers end to end, with no test override: the fully enraged boss empties a full
## field that stands still, the reinforcement comes once and is not hit by the strike that
## emptied the field, and the second emptied field loses the run with soldiers still waiting.
func test_the_real_boss_empties_a_standing_army_reinforced_once_then_beats_it() -> void:
	var w := SimWorld.new(RunConfig.new(7, RunConfig.Mode.BATTLE), DataRegistry.load_dir())
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	input = SimInput.new()
	input.army_field = 300
	input.army_reserve = 300
	input.boss_time_to = w.boss.enrage_full_at
	w.step(input)
	var rescues := 0
	var idle := SimInput.new()
	var ev := SimEventBuffer.new()
	for k in 60 * 90:
		w.step(idle)
		ev = w.drain_events(ev)
		if ev.count_of(RESCUE) > 0:
			rescues += ev.count_of(RESCUE)
			assert_eq(w.soldier_count, 90, "all ninety stand after the step that emptied the field")
		if w.phase != SimWorld.Phase.BOSS:
			break
	assert_eq(rescues, 1)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	assert_true(w.boss.front_wiped)
	assert_eq(w.soldier_count, 0)
	assert_gt(w.reserve_count, 150, "most of the reserve never fought")
