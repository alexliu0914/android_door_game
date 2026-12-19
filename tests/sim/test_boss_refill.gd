extends GutTest
## P4-A5 (D32, ARCHITECTURE.md 4.18): in the boss fight the reserve waits 2 s after a casualty,
## then joins at 15 soldiers a second; another casualty starts the wait again, a harmless attack
## does not; nothing is saved up. Before the boss a fallen soldier is still replaced at once.


func test_before_the_boss_a_fallen_soldier_is_replaced_in_the_same_step() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var input := BossRefillKit.safe()
	input.army_field = 300
	input.army_reserve = 50
	w.step(input)
	SimTestKit.drain(w)
	BossRefillKit.kill(w, 20)
	assert_eq(w.soldier_count, 300)
	assert_eq(w.reserve_count, 30)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.SOLDIER_KILLED), 20)
	assert_gt(ev.value[_find(ev, SimEventBuffer.Kind.SOLDIER_KILLED)], 0.0, "the newcomer's ident")
	assert_eq(w.boss.refill_wait_left, 0.0)


func test_no_refill_for_two_seconds_after_a_casualty() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	assert_eq(w.soldier_count, 260)
	assert_eq(w.reserve_count, 100)
	assert_almost_eq(w.boss.refill_wait_left, 2.0, 1e-6)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS)
	assert_eq(w.soldier_count, 260, "still none 2 s later")
	assert_eq(w.boss.refill_wait_left, 0.0)
	assert_true(w.boss.refilling)


func test_the_first_soldier_joins_on_the_fourth_step_after_the_wait() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL - 1)
	assert_eq(w.soldier_count, 260, "not a step early")
	BossRefillKit.run(w, 1)
	assert_eq(w.soldier_count, 261)
	assert_eq(w.reserve_count, 99)


func test_fifteen_join_each_second_after_the_wait() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 60)
	assert_eq(w.soldier_count, 275)
	BossRefillKit.run(w, 60)
	assert_eq(w.soldier_count, 290)
	assert_eq(w.reserve_count, 70)
	assert_eq(w.soldier_total, 360, "nobody made or lost by refilling")


func test_another_casualty_starts_the_wait_again_and_drops_the_part_gathered() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	# Two steps into the refill: half a soldier gathered.
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 2)
	BossRefillKit.kill(w, 1)
	assert_eq(w.soldier_count, 259)
	assert_almost_eq(w.boss.refill_wait_left, 2.0, 1e-6)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL - 1)
	assert_eq(w.soldier_count, 259, "the half soldier from before the casualty is gone")
	BossRefillKit.run(w, 1)
	assert_eq(w.soldier_count, 260)


func test_a_casualty_during_the_wait_starts_it_again() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, 100)
	BossRefillKit.kill(w, 1)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS)
	assert_eq(w.soldier_count, 259)
	BossRefillKit.run(w, BossRefillKit.STEPS_PER_REFILL)
	assert_eq(w.soldier_count, 260)


func test_an_attack_that_takes_nobody_does_not_start_the_wait() -> void:
	# No invincibility here: the boss's charge really lands, on an empty strip.
	var w := BossRefillKit.fight(4, 0)
	SimTestKit.run_until(
		w, func(x: SimWorld) -> bool: return x.boss.state == BossSim.State.TELEGRAPH
	)
	# The strip is 2 m wide around the squad; step 4 m aside within the warning.
	SimTestKit.run(w, 30, SimTestKit.input(4.0 / 30.0))
	SimTestKit.drain(w)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.state == BossSim.State.RECOVER)
	var ev := SimTestKit.drain(w)
	var hit := _find(ev, SimEventBuffer.Kind.BOSS_CHARGE_HIT)
	assert_gt(hit, -1, "the charge landed")
	assert_eq(ev.value[hit], 0.0, "on nobody")
	assert_eq(ev.count_of(SimEventBuffer.Kind.SOLDIER_KILLED), 0)
	assert_eq(w.boss.refill_wait_left, 0.0, "so the wait did not start")


func test_the_field_never_exceeds_its_capacity() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 5)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 600)
	assert_eq(w.soldier_count, 300)
	assert_eq(w.reserve_count, 95)
	assert_false(w.boss.refilling)


func test_a_short_reserve_gives_what_it_has_and_no_more() -> void:
	var w := BossRefillKit.fight(300, 3)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 600)
	assert_eq(w.soldier_count, 263)
	assert_eq(w.reserve_count, 0)
	assert_eq(w.soldier_total, 263)


func test_no_reserve_means_no_new_soldiers() -> void:
	var w := BossRefillKit.fight(300, 0)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 600)
	assert_eq(w.soldier_count, 260)


func test_a_full_field_saves_nothing_up_for_later() -> void:
	var w := BossRefillKit.fight(300, 100)
	# Ten seconds at full strength: were credit saved, the next refill would come as a burst.
	BossRefillKit.run(w, 600)
	assert_eq(SimTestKit.state(w).boss_refill_credit, 0.0)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL - 1)
	assert_eq(w.soldier_count, 260)
	BossRefillKit.run(w, 1)
	assert_eq(w.soldier_count, 261, "one soldier, not a burst")


func test_the_wait_saves_nothing_up_either() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS)
	assert_eq(SimTestKit.state(w).boss_refill_credit, 0.0)


func test_the_credit_is_dropped_when_the_field_fills_or_the_reserve_empties() -> void:
	var w := BossRefillKit.fight(300, 100, {"battle.boss_refill.rate": 50})
	BossRefillKit.kill(w, 1)
	# 50 a second gathers 5/6 a step: the one free place is filled with credit left over.
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 2)
	assert_eq(w.soldier_count, 300)
	assert_eq(SimTestKit.state(w).boss_refill_credit, 0.0)


func test_refills_come_from_the_squad_unit_first_then_any_other_type() -> void:
	var w := BossRefillKit.fight(300, 2)
	var s := SimTestKit.state(w)
	s.reserve_by_type[2] = 3
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + 2 * BossRefillKit.STEPS_PER_REFILL)
	assert_eq(s.reserve_by_type[0], 0, "the two rifles went first")
	assert_eq(s.reserve_by_type[2], 3)
	BossRefillKit.run(w, 3 * BossRefillKit.STEPS_PER_REFILL)
	assert_eq(s.reserve_by_type[2], 0)
	var heavies := 0
	for i in s.soldiers.count:
		heavies += 1 if s.soldiers.type_id[i] == 2 else 0
	assert_eq(heavies, 3)
	assert_eq(w.soldier_total, 265)


func test_newcomers_arrive_with_full_health_and_an_event() -> void:
	var w := BossRefillKit.fight(300, 100)
	BossRefillKit.kill(w, 40)
	SimTestKit.drain(w)
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.SOLDIERS_ADDED), 1)
	assert_eq(ev.count_of(SimEventBuffer.Kind.SOLDIER_LANDED), 1)
	assert_eq(w.soldier_hp[w.soldier_count - 1], 100.0)


func test_the_wait_and_rate_come_from_the_data() -> void:
	var quick := {"battle.boss_refill.wait": 0.5, "battle.boss_refill.rate": 30}
	var w := BossRefillKit.fight(300, 100, quick)
	BossRefillKit.kill(w, 40)
	BossRefillKit.run(w, 30 + 1)
	assert_eq(w.soldier_count, 260)
	BossRefillKit.run(w, 1)
	assert_eq(w.soldier_count, 261)
	BossRefillKit.run(w, 60)
	assert_eq(w.soldier_count, 291)


func _find(ev: SimEventBuffer, kind: int) -> int:
	for i in ev.count:
		if ev.kind[i] == kind:
			return i
	return -1
