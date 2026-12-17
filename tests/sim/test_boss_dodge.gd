extends GutTest
## Dodge feedback (P4-A2, ARCHITECTURE.md 4.15, BossDodge): the loss standing still would have cost
## is counted when the warning starts with the same rule as the landing; a perfect dodge loses
## nobody of an attack that would have hit, a dodge loses at most half of it. Never for an attack
## that could not hit, a cancelled one, under the debug invincibility, for the lane-wide enraged
## charge, or when the squad never moved; at most once an attack, and no reward of any kind.

const KIND := BossAttack.Kind
const RESULT := BossDodge.Result


func _world(extra: int, more: Dictionary = {}) -> SimWorld:
	var o := load("res://tests/sim/test_boss_smash.gd").overrides() as Dictionary
	o.merge(more, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _forced(force: int, lateral: float = 0.0, invincible: bool = false) -> SimInput:
	var i := SimTestKit.input(lateral, 0, invincible)
	i.boss_attack = force
	return i


## Runs one attack of `force` to its end; `during` is the input while it warns. Returns the
## BOSS_DODGED results seen and the soldiers it knocked out (-1 if it never landed).
func _attack(w: SimWorld, force: int, during: SimInput) -> Array:
	var wait := _forced(force)
	while w.boss.state != BossSim.State.TELEGRAPH:
		w.step(wait)
	var results := []
	var knocked := -1
	for k in SimTestKit.seconds(4.0):
		w.step(during)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			match ev.kind[i]:
				SimEventBuffer.Kind.BOSS_DODGED:
					results.append(ev.ival[i])
				SimEventBuffer.Kind.BOSS_CHARGE_HIT, SimEventBuffer.Kind.BOSS_JUMP_LANDED:
					knocked = int(ev.value[i])
				SimEventBuffer.Kind.BOSS_SMASH_LANDED:
					knocked = int(ev.value[i])
		if w.boss.state == BossSim.State.RECOVER:
			break
	return [results, knocked]


func test_moving_out_of_a_jump_is_a_perfect_dodge() -> void:
	var w := _world(10)
	var out := _attack(w, BossAttack.Force.JUMP, _forced(BossAttack.Force.JUMP, 8.0 / 60.0))
	assert_eq(out[1], 0)
	assert_eq(out[0], [RESULT.PERFECT])


func test_standing_still_is_no_dodge_and_the_estimate_is_the_real_loss() -> void:
	for force in [BossAttack.Force.CHARGE, BossAttack.Force.JUMP, BossAttack.Force.SMASH]:
		var w := _world(40)
		var wait := _forced(force)
		while w.boss.state != BossSim.State.TELEGRAPH:
			w.step(wait)
		var expected := w.boss.expected_loss
		var out := _attack(w, force, _forced(force))
		assert_eq(out[0], [], "force %d: no feedback without moving" % force)
		assert_eq(out[1], expected, "force %d: same rule for the estimate and the hit" % force)


func test_a_small_sway_is_not_a_dodge() -> void:
	# Below dodge.min_move (0.5 m) the squad has not really moved.
	var w := _world(10)
	var sway := _forced(BossAttack.Force.JUMP, 0.004)
	var out := _attack(w, BossAttack.Force.JUMP, sway)
	assert_eq(out[0], [])


func test_invincibility_gives_no_feedback() -> void:
	var w := _world(10)
	var out := _attack(w, BossAttack.Force.JUMP, _forced(BossAttack.Force.JUMP, 8.0 / 60.0, true))
	assert_eq(out[0], [])


func test_a_cancelled_attack_gives_no_feedback() -> void:
	var w := _world(10)
	var wait := _forced(BossAttack.Force.JUMP)
	while w.boss.state != BossSim.State.TELEGRAPH:
		w.step(wait)
	var st := SimTestKit.state(w)
	BossSim.damage(st, st.boss_hp, 0.0, 0.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0), _forced(BossAttack.Force.JUMP, 8.0 / 60.0))
	var ev := SimTestKit.drain(w)
	for i in ev.count:
		assert_ne(ev.kind[i], SimEventBuffer.Kind.BOSS_DODGED)


func test_the_lane_wide_charge_cannot_be_dodged() -> void:
	var w := _world(10, {"bosses.bosses.0.enrage.strip_width": 9.0})
	var st := SimTestKit.state(w)
	st.boss_time = 700.0
	var wait := _forced(BossAttack.Force.CHARGE)
	while w.boss.state != BossSim.State.TELEGRAPH:
		w.step(wait)
	assert_false(w.boss.dodgeable)
	var out := _attack(w, BossAttack.Force.CHARGE, _forced(BossAttack.Force.CHARGE, 8.0 / 60.0))
	assert_eq(out[0], [])


func test_the_judgement() -> void:
	var w := _world(10)
	var st := SimTestKit.state(w)
	st.boss_dodgeable = true
	st.boss_expected_loss = 10
	st.boss_warn_squad_x = 0.0
	st.squad_x = 1.0
	assert_eq(BossDodge.judge(st, 0), RESULT.PERFECT)
	assert_eq(BossDodge.judge(st, 5), RESULT.PARTIAL, "half is still a dodge")
	assert_eq(BossDodge.judge(st, 6), -1, "more than half is not")
	st.squad_x = 0.3
	assert_eq(BossDodge.judge(st, 0), -1, "did not move")
	st.squad_x = 1.0
	st.boss_expected_loss = 0
	assert_eq(BossDodge.judge(st, 0), -1, "could not hit anyway")
	st.boss_expected_loss = 10
	st.boss_dodgeable = false
	assert_eq(BossDodge.judge(st, 0), -1, "could not be dodged")
	st.boss_dodgeable = true
	st.invincible = true
	assert_eq(BossDodge.judge(st, 0), -1, "debug invincibility")


func test_feedback_comes_at_most_once_an_attack_and_gives_nothing() -> void:
	var w := _world(30)
	var weave := SimInput.new()
	var events := 0
	var attacks := 0
	var power := w.power
	for k in SimTestKit.seconds(40.0):
		weave.lateral = 3.0 / 60.0 * signf(sin(k / 40.0))
		w.step(weave)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			if ev.kind[i] == SimEventBuffer.Kind.BOSS_DODGED:
				events += 1
			if (
				ev.kind[i]
				in [
					SimEventBuffer.Kind.BOSS_CHARGE_HIT,
					SimEventBuffer.Kind.BOSS_JUMP_LANDED,
					SimEventBuffer.Kind.BOSS_SMASH_LANDED,
				]
			):
				attacks += 1
		if w.phase != SimWorld.Phase.BOSS:
			break
	assert_lte(events, attacks)
	assert_lte(w.power, power, "a dodge never adds power")
