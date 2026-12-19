extends GutTest
## P4-A5 (D33, ARCHITECTURE.md 4.18): the first fully enraged lane-wide charge that takes anyone
## ends the ordinary refill for the rest of the fight; the one emergency reinforcement stays.
## Without that rule a boss kept above half health and a reserve feed each other one soldier per
## charge for minutes (the two-soldier stall).

const RESCUE := SimEventBuffer.Kind.BOSS_RESCUE
const CHARGE_HIT := SimEventBuffer.Kind.BOSS_CHARGE_HIT
const TELEGRAPH := BossSim.State.TELEGRAPH
## The test boss's enraged strip covers the lane; soldiers deal no damage (BossRefillKit).
const LANE := {"bosses.bosses.0.enrage.strip_width": 9.0}
## The same with a trickle too slow to matter, so a lone soldier stays alone until the charge.
const LONE := {"bosses.bosses.0.enrage.strip_width": 9.0, "battle.boss_refill.rate": 0.1}


## A fight with the clock at `seconds`, charges only, the boss standing still.
func _fight(field: int, reserve: int, seconds: float, overrides: Dictionary = LANE) -> SimWorld:
	var w := BossRefillKit.fight(field, reserve, overrides)
	var input := _charges()
	input.boss_time_to = seconds
	w.step(input)
	SimTestKit.drain(w)
	return w


func _charges() -> SimInput:
	var input := SimInput.new()
	input.boss_attack = BossAttack.Force.CHARGE
	input.boss_hold = true
	return input


## Steps until a charge lands; returns how many it took, or -1 if none landed.
func _next_charge(w: SimWorld, input: SimInput = null) -> int:
	var each := _charges() if input == null else input
	var ev := SimEventBuffer.new()
	for k in 1200:
		w.step(each)
		ev = w.drain_events(ev)
		for i in ev.count:
			if ev.kind[i] == CHARGE_HIT:
				return roundi(ev.value[i])
		if w.phase != SimWorld.Phase.BOSS:
			break
	return -1


## Fight seconds at which the test boss is fully enraged.
func _full_at() -> float:
	return _probe().boss.enrage_full_at


## The shipped numbers: two soldiers, a large reserve, a fully enraged boss kept above half
## health. Returns [phase, rescues, reserve, most joined in a step outside the rescue, steps,
## stopped, state hash].
func _stall(run_seed: int) -> Array:
	var w := SimWorld.new(RunConfig.new(run_seed, RunConfig.Mode.BATTLE), DataRegistry.load_dir())
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	input = SimInput.new()
	input.boss_time_to = w.boss.enrage_full_at
	w.step(input)
	var idle := SimInput.new()
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.state == BossSim.State.CHARGE)
	input = SimInput.new()
	input.army_field = 2
	input.army_reserve = 600
	w.step(input)
	var s := SimTestKit.state(w)
	# As a casualty of an earlier attack left it: the reserve is waiting, not trickling.
	s.boss_refill_wait = BossRefill.wait_steps(s)
	var rescues := 0
	var joined := 0
	var steps := 0
	var ev := SimEventBuffer.new()
	while steps < 60 * 90 and w.phase == SimWorld.Phase.BOSS:
		s.boss_hp = s.boss_max_hp
		var before := w.soldier_count
		w.step(idle)
		steps += 1
		ev = w.drain_events(ev)
		if ev.count_of(RESCUE) > 0:
			rescues += 1
		else:
			joined = maxi(joined, w.soldier_count - before)
	return [w.phase, rescues, w.reserve_count, joined, steps, w.boss.refill_stopped, w.state_hash()]


func test_two_soldiers_and_a_reserve_no_longer_stall_a_boss_above_half_health() -> void:
	var r := _stall(7)
	assert_eq(r[0], SimWorld.Phase.LOST, "the fight ends instead of cycling 2-3 soldiers")
	assert_lt(r[4], 60 * 60, "within a minute of the full enrage")
	assert_true(r[5], "the ordinary refill stopped")
	assert_eq(r[1], 1, "the one reinforcement still came")
	assert_eq(r[2], 510, "only the reinforcement's ninety left the reserve")
	assert_eq(r[3], 0, "nobody trickled in between the lane-wide charges")


func test_the_stall_fix_replays_identically() -> void:
	assert_eq(_stall(11), _stall(11))


func test_the_first_fully_enraged_charge_that_takes_anyone_stops_the_refill() -> void:
	var w := _fight(300, 300, _full_at())
	assert_false(w.boss.refill_stopped, "not by the clock alone")
	var knocked := _next_charge(w)
	assert_gt(knocked, 0)
	assert_true(w.boss.refill_stopped)
	assert_eq(w.boss.refill_wait_left, 0.0, "no wait is left running")
	assert_eq(SimTestKit.state(w).boss_refill_credit, 0.0)
	assert_false(w.boss.refilling)


func test_once_stopped_nobody_joins_and_the_reserve_keeps_every_soldier() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	var field := w.soldier_count
	var reserve := w.reserve_count
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS * 6)
	assert_eq(w.soldier_count, field)
	assert_eq(w.reserve_count, reserve, "stopping takes nobody out of the reserve")
	assert_true(w.boss.refill_stopped, "and it never starts again in this fight")


func test_several_charges_later_the_field_only_shrinks() -> void:
	var w := _fight(300, 300, _full_at())
	var last := w.soldier_count
	for k in 4:
		assert_gt(_next_charge(w), 0)
		assert_lt(w.soldier_count, last)
		last = w.soldier_count
	assert_eq(w.reserve_count, 300)


func test_the_reinforcement_still_comes_once_and_does_not_restart_the_refill() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	BossRefillKit.wipe(w)
	assert_eq(w.soldier_count, 90)
	assert_eq(w.reserve_count, 210)
	assert_true(w.boss.rescue_used)
	assert_true(w.boss.refill_stopped)
	assert_eq(w.boss.refill_wait_left, 0.0, "the reinforcement starts no wait either")
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS * 6)
	assert_eq(w.soldier_count, 90, "nobody follows the ninety")
	assert_eq(w.reserve_count, 210)


func test_emptied_again_after_the_stop_the_run_is_lost_with_the_reserve_untouched() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	BossRefillKit.wipe(w)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	assert_true(w.boss.front_wiped)
	assert_eq(w.reserve_count, 210)


func test_a_boss_that_dies_as_the_field_empties_after_the_stop_still_wins() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	BossRefillKit.wipe(w)
	SimTestKit.state(w).boss_hp = 0.0
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_false(w.boss.front_wiped)


func test_an_ordinary_charge_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, 0.0)
	assert_gt(_next_charge(w), 0)
	assert_false(w.boss.refill_stopped)
	assert_gt(w.boss.refill_wait_left, 0.0, "the usual wait started")
	var field := w.soldier_count
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL)
	assert_eq(w.soldier_count, field + 1, "and the usual trickle follows")


func test_a_charge_while_the_enrage_builds_up_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, _probe().boss.enrage_after + 1.0)
	assert_true(w.boss.enraged)
	assert_gt(_next_charge(w), 0)
	assert_false(w.boss.refill_stopped)


func test_the_last_phase_alone_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, 0.0)
	var input := _charges()
	# The test boss has two phases.
	input.boss_phase_to = 1
	w.step(input)
	assert_eq(w.boss.phase, 1)
	assert_gt(_next_charge(w), 0)
	assert_false(w.boss.refill_stopped)


func test_a_fully_enraged_charge_that_misses_everyone_does_not_stop_the_refill() -> void:
	# Without the lane-wide strip the enraged charge can still be stepped around.
	var w := _fight(4, 0, _full_at(), {})
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.state == TELEGRAPH)
	var aside := _charges()
	aside.lateral = 4.0 / 30.0
	SimTestKit.run(w, 30, aside)
	assert_eq(_next_charge(w), 0, "the charge landed on nobody")
	assert_false(w.boss.refill_stopped)


func test_a_fully_enraged_charge_narrower_than_the_lane_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, _full_at(), {})
	assert_gt(_next_charge(w), 0, "it hits the army that stands still")
	assert_false(w.boss.refill_stopped, "only the charge nobody can dodge counts")
	assert_gt(w.boss.refill_wait_left, 0.0)


func test_the_stopping_charge_that_empties_the_field_brings_the_ninety_and_no_wait() -> void:
	var w := _fight(1, 300, _full_at(), LONE)
	var knocked := _next_charge(w)
	assert_eq(knocked, 1)
	assert_true(w.boss.refill_stopped)
	assert_true(w.boss.rescue_used)
	assert_eq(w.soldier_count, 90)
	assert_eq(w.reserve_count, 210)
	assert_eq(w.boss.refill_wait_left, 0.0)


func test_debug_invincibility_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, _full_at())
	var input := _charges()
	input.invincible = true
	assert_eq(_next_charge(w, input), 0)
	assert_false(w.boss.refill_stopped)
	assert_eq(w.boss.refill_wait_left, 0.0)


func test_a_cancelled_fully_enraged_charge_does_not_stop_the_refill() -> void:
	var w := _fight(300, 300, _full_at())
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.state == TELEGRAPH)
	SimTestKit.state(w).boss_hp = 0.0
	w.step(_charges())
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_false(w.boss.refill_stopped)


func test_a_charge_warned_before_the_full_enrage_does_not_count_when_it_lands_after() -> void:
	var w := _fight(300, 300, 0.0)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.state == TELEGRAPH)
	# The clock passes the full enrage while the warning is on screen.
	var input := _charges()
	input.boss_time_to = w.boss.enrage_full_at
	w.step(input)
	assert_true(w.boss.fully_enraged)
	assert_gt(_next_charge(w), 0)
	assert_false(w.boss.refill_stopped, "what was warned is what lands")
	assert_gt(_next_charge(w), 0)
	assert_true(w.boss.refill_stopped, "the next one was warned fully enraged")


func test_the_debug_army_command_starts_the_ordinary_refill_afresh() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	assert_true(w.boss.refill_stopped)
	var input := BossRefillKit.safe()
	input.army_field = 30
	input.army_reserve = 300
	w.step(input)
	assert_false(w.boss.refill_stopped)
	BossRefillKit.run(w, BossRefillKit.STEPS_PER_REFILL * 2)
	assert_gt(w.soldier_count, 30, "the reserve trickles in again")


func test_the_next_fight_of_a_new_run_refills_again() -> void:
	var w := _fight(300, 300, _full_at())
	_next_charge(w)
	assert_true(SimTestKit.state(w).boss_refill_stopped)
	# What "play again" does: a new SimWorld (BattleApp.start_run), here taken into its boss fight.
	var again := _fight(300, 300, 0.0)
	assert_false(again.boss.refill_stopped)
	assert_false(SimTestKit.state(again).boss_attack_full)
	assert_gt(_next_charge(again), 0)
	assert_gt(again.boss.refill_wait_left, 0.0, "the ordinary wait runs as in any new fight")


func test_the_stop_and_the_locked_attack_are_part_of_the_state_hash() -> void:
	var w := BossRefillKit.fight(30, 300)
	var s := SimTestKit.state(w)
	var base := w.state_hash()
	for field: String in ["boss_refill_stopped", "boss_attack_full"]:
		s.set(field, true)
		assert_ne(w.state_hash(), base, field + " is hashed")
		s.set(field, false)
	assert_eq(w.state_hash(), base)


## Any fight of the test boss, to read its enrage times from.
func _probe() -> SimWorld:
	return BossRefillKit.fight(1, 0, LANE)
