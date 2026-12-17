extends GutTest
## The boss's ground smash and the three-way attack choice (P4-A2, ARCHITECTURE.md 4.15): only
## close in front of the army, a rectangle from the boss's front towards the army locked when the
## warning starts, inside the lane, landing once on the soldiers inside it, at most the locked
## share; a phase change never alters it, death cancels it, and the boss stays close afterwards.
## Test boss: SimTestKit.boss_moves with near_gap 1.5, retreat 2-3.5 and the smash of data/
## (phase 0: 1.1 s, 3.2 x 3.0 m, 12%; phase 1: 0.9 s, 3.6 x 3.0 m, 15%; max_gap 2 m).

const STATE := BossSim.State
const KIND := BossAttack.Kind
const MAX_GAP := 2.0
const HALF_LANE := 4.5

var _smash := SimInput.new()


func before_each() -> void:
	_smash = SimInput.new()
	_smash.boss_attack = BossAttack.Force.SMASH
	_smash.invincible = false


static func overrides() -> Dictionary:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o["bosses.bosses.0.first_cooldown"] = 0.5
	# The fixture's enrage would shorten the warnings; tests of it set the clock themselves.
	o["bosses.bosses.0.enrage.after"] = 600.0
	o["bosses.bosses.0.motion"]["near_gap"] = 1.5
	o["bosses.bosses.0.motion"]["retreat_min"] = 2.0
	o["bosses.bosses.0.motion"]["retreat_max"] = 3.5
	o["bosses.bosses.0.smash"] = {
		"max_gap": MAX_GAP,
		"phases":
		[
			{"telegraph": 1.1, "width": 3.2, "depth": 3.0, "hit_ratio": 0.12, "recover": 0.5},
			{"telegraph": 0.9, "width": 3.6, "depth": 3.0, "hit_ratio": 0.15, "recover": 0.4},
		],
	}
	return o


func _world(extra: int = 0, more: Dictionary = {}, jump: bool = true) -> SimWorld:
	var o := overrides()
	o.merge(more, true)
	if not jump:
		o.erase("bosses.bosses.0.jump")
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _until(w: SimWorld, cond: Callable, input: SimInput, limit: int = 3600) -> bool:
	for k in limit:
		if cond.call(w):
			return true
		w.step(input)
	return false


func _warning(w: SimWorld) -> bool:
	return w.boss.state == STATE.TELEGRAPH and w.boss.attack_kind == KIND.SMASH


func _count(ev: SimEventBuffer, kind: SimEventBuffer.Kind) -> int:
	var n := 0
	for i in ev.count:
		n += 1 if ev.kind[i] == kind else 0
	return n


func _gap(w: SimWorld) -> float:
	return BossSim.army_front(SimTestKit.state(w)) - (w.boss.z + w.boss.depth * 0.5)


func test_it_only_smashes_once_close_in_front_of_the_army() -> void:
	var w := _world(20)
	var rested := 0
	while not _warning(w) and rested < 3600:
		assert_eq(w.boss.attacks, 0, "no other attack while the forced smash waits")
		w.step(_smash)
		rested += 1
	assert_true(_warning(w))
	assert_gt(rested, SimTestKit.seconds(1.0), "it had to walk in first")
	assert_between(_gap(w), 0.0, MAX_GAP + 1e-4)


func test_the_rectangle_is_locked_in_front_of_the_boss() -> void:
	var w := _world(20)
	_until(w, _warning, _smash)
	var ev := SimTestKit.drain(w)
	var i := -1
	for k in ev.count:
		if ev.kind[k] == SimEventBuffer.Kind.BOSS_SMASH_TELEGRAPH:
			i = k
	assert_gte(i, 0)
	assert_almost_eq(ev.x[i], w.boss.target_x, 1e-5)
	assert_almost_eq(ev.z[i], w.boss.z + w.boss.depth * 0.5, 1e-5, "from the boss's front")
	assert_almost_eq(ev.value[i], 1.1, 1e-4)
	assert_almost_eq(w.boss.smash_width, 3.2, 1e-5)
	assert_almost_eq(w.boss.smash_depth, 3.0, 1e-5)
	assert_almost_eq(w.boss.attack_hit_ratio, 0.12, 1e-5)
	assert_gt(w.boss.expected_loss, 0, "it covers someone")
	var x := w.boss.target_x
	var z := w.boss.target_z
	var moving := SimTestKit.input(4.0 / 60.0)
	moving.boss_attack = BossAttack.Force.SMASH
	for k in 30:
		w.step(moving)
		if not _warning(w):
			break
		assert_eq(w.boss.target_x, x, "the rectangle never follows the squad")
		assert_eq(w.boss.target_z, z)
		assert_almost_eq(w.boss.smash_width, 3.2, 1e-5)


func test_the_rectangle_stays_on_the_lane_at_either_wall() -> void:
	for side: float in [-1.0, 1.0]:
		var w := _world(30)
		var to_wall := SimTestKit.input(side * 8.0 / 60.0)
		to_wall.boss_attack = BossAttack.Force.SMASH
		_until(w, _warning, to_wall)
		var half := w.boss.smash_width * 0.5
		assert_lte(absf(w.boss.target_x) + half, HALF_LANE + 1e-4, "inside the lane")
		assert_gte(HALF_LANE - half - absf(w.boss.target_x), 0.0)
		var open := HALF_LANE * 2.0 - w.boss.smash_width
		assert_gt(open, 5.0, "the other side stays open")


func test_it_lands_once_only_on_soldiers_inside_it() -> void:
	var w := _world(99)
	_until(w, _warning, _smash)
	var st := SimTestKit.state(w)
	var inside := BossStrike.targets(st).size()
	var landed := 0
	var knocked := -1
	for k in SimTestKit.seconds(3.0):
		var field := w.soldier_count
		w.step(_smash)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			if ev.kind[i] == SimEventBuffer.Kind.BOSS_SMASH_LANDED:
				landed += 1
				knocked = int(ev.value[i])
				assert_lte(knocked, maxi(1, floori(field * 0.12 + 1e-6)), "at most the share")
		if landed > 0:
			break
	assert_eq(landed, 1, "one resolution")
	assert_eq(knocked, mini(inside, 12), "those inside, up to the cap of 100 x 12%")
	assert_eq(w.boss.state, STATE.RECOVER)


func test_soldiers_outside_the_rectangle_are_never_hit() -> void:
	var w := _world(299)
	_until(w, _warning, _smash)
	var st := SimTestKit.state(w)
	var hit := BossStrike.targets(st)
	var so := st.soldiers
	var half := w.boss.smash_width * 0.5
	var far := w.boss.target_z + w.boss.smash_depth
	for i in hit:
		var r := st.unit_radius[so.type_id[i]]
		assert_lte(absf(so.pos_x[i] - w.boss.target_x), half + r + 1e-5)
		assert_between(so.pos_z[i], w.boss.target_z - r - 1e-5, far + r + 1e-5)
	assert_lt(hit.size(), so.count, "a full army is not all inside")


func test_a_phase_change_mid_warning_changes_nothing_shown() -> void:
	var w := _world(20)
	_until(w, _warning, _smash)
	var total := w.boss.telegraph_total
	BossSim.damage(SimTestKit.state(w), w.boss.hp * 0.6, 0.0, 0.0)
	assert_eq(w.boss.phase, 1)
	w.step(_smash)
	assert_almost_eq(w.boss.smash_width, 3.2, 1e-5, "phase 1 would be 3.6")
	assert_almost_eq(w.boss.attack_hit_ratio, 0.12, 1e-5)
	assert_almost_eq(w.boss.telegraph_total, total, 1e-5)


func test_death_cancels_a_smash_still_to_land() -> void:
	var w := _world(20)
	_until(w, _warning, _smash)
	SimTestKit.drain(w)
	var st := SimTestKit.state(w)
	BossSim.damage(st, st.boss_hp, 0.0, 0.0)
	var ev := SimTestKit.drain(w)
	assert_eq(_count(ev, SimEventBuffer.Kind.BOSS_ATTACK_CANCELLED), 1)
	SimTestKit.run(w, SimTestKit.seconds(2.0), _smash)
	ev = SimTestKit.drain(w)
	assert_eq(_count(ev, SimEventBuffer.Kind.BOSS_SMASH_LANDED), 0)
	assert_eq(_count(ev, SimEventBuffer.Kind.BOSS_DODGED), 0)
	assert_eq(w.soldier_total, 21)


func test_after_a_smash_it_stays_close() -> void:
	var w := _world(20)
	_until(w, func(x: SimWorld) -> bool: return x.boss.state == STATE.RECOVER, _smash)
	var gap := w.boss.gap
	_until(w, func(x: SimWorld) -> bool: return x.boss.state == STATE.REST, _smash)
	assert_eq(w.boss.move_state, BossMotion.Move.HOLD, "it stands a moment")
	assert_eq(w.boss.gap, gap, "no retreat")
	assert_lte(_gap(w), MAX_GAP + 1e-4)


func test_the_attacks_never_repeat_and_the_smash_only_comes_close() -> void:
	# Rests long enough for the boss to close in again after backing off.
	var w := _world(
		60, {"bosses.bosses.0.phases.0.cooldown": 3.0, "bosses.bosses.0.phases.1.cooldown": 3.0}
	)
	var guarded := SimTestKit.input(0.0, 0, true)
	var kinds := PackedInt32Array()
	var last := -1
	for k in SimTestKit.seconds(90.0):
		w.step(guarded)
		if w.boss.attacks != kinds.size():
			kinds.append(w.boss.attack_kind)
			assert_ne(w.boss.attack_kind, last, "never the same twice in a row")
			last = w.boss.attack_kind
			if w.boss.attack_kind == KIND.SMASH:
				assert_between(_gap(w), 0.0, MAX_GAP + 1e-4)
	for kind in [KIND.CHARGE, KIND.JUMP, KIND.SMASH]:
		assert_has(kinds, kind, "all three come in a normal fight")


func test_fully_enraged_only_the_charge_comes() -> void:
	var w := _world(30, {"bosses.bosses.0.enrage.after": 10.0})
	var st := SimTestKit.state(w)
	st.boss_time = 30.0
	var guarded := SimTestKit.input(0.0, 0, true)
	var seen := w.boss.attacks
	for k in SimTestKit.seconds(20.0):
		w.step(guarded)
		if w.boss.attacks != seen:
			seen = w.boss.attacks
			assert_eq(w.boss.attack_kind, KIND.CHARGE)


func test_without_other_candidates_the_charge_is_the_fallback() -> void:
	# No jump, and right after a charge the boss is too far to smash: only the charge is left.
	var w := _world(20, {}, false)
	var st := SimTestKit.state(w)
	st.boss_attack_kind = KIND.CHARGE
	st.boss_z = -12.0
	var def := st.boss_def()
	assert_false(def.has_jump)
	assert_eq(BossChoice.choose(st, def, 0.0), KIND.CHARGE)
