extends GutTest
## The boss's jump (P4-A, ARCHITECTURE.md 4.13, D25): the landing circle is locked where the squad
## stood when the warning started; the boss crouches in place, flies to it, can be hit the whole
## way, and lands once, knocking out only soldiers inside the circle, nearest first, at most the
## locked share of the field. Its death cancels a jump still to land.
## Test boss (SimTestKit.boss_moves): 2 x 1 m; phase 0 warns 1.3 s, radius 1.8 m, 20%, flies 0.6 s;
## phase 1 warns 1.0 s, radius 2.0 m, 25%. The landing point is 0.5 m behind the army's front.

const STATE := BossSim.State
const KIND := BossAttack.Kind

var _jump := SimInput.new()


func before_each() -> void:
	_jump = SimInput.new()
	_jump.boss_attack = BossAttack.Force.JUMP


func _world(overrides: Dictionary = {}, extra: int = 0) -> SimWorld:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o["bosses.bosses.0.first_cooldown"] = 0.5
	o.merge(overrides, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _until_state(w: SimWorld, state: int, input: SimInput, limit: int = 1200) -> int:
	for k in limit:
		if w.boss.state == state:
			return k
		w.step(input)
	return -1


func _find(ev: SimEventBuffer, kind: SimEventBuffer.Kind) -> int:
	for i in ev.count:
		if ev.kind[i] == kind:
			return i
	return -1


func test_the_warning_marks_a_circle_where_the_squad_stands() -> void:
	var w := _world()
	_until_state(w, STATE.TELEGRAPH, _jump)
	var ev := SimTestKit.drain(w)
	var i := _find(ev, SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH)
	assert_gte(i, 0)
	assert_eq(w.boss.attack_kind, KIND.JUMP)
	assert_almost_eq(ev.x[i], w.squad_x, 1e-4)
	assert_almost_eq(ev.z[i], 0.5, 1e-4, "army front + reach")
	assert_almost_eq(ev.value[i], 1.3, 1e-4)
	assert_gte(ev.value[i], 0.8, "GAME_DESIGN 7: warning of 0.8 s or more")
	assert_almost_eq(w.boss.jump_radius, 1.8, 1e-5)
	assert_almost_eq(w.boss.attack_hit_ratio, 0.2, 1e-5)


func test_the_circle_does_not_follow_the_squad() -> void:
	var w := _world()
	_until_state(w, STATE.TELEGRAPH, _jump)
	var x := w.boss.target_x
	var z := w.boss.target_z
	var moving := SimTestKit.input(3.0 / 60.0)
	moving.boss_attack = BossAttack.Force.JUMP
	for k in 40:
		w.step(moving)
		assert_eq(w.boss.target_x, x, "locked when the warning started")
		assert_eq(w.boss.target_z, z)
		assert_almost_eq(w.boss.jump_radius, 1.8, 1e-5)


func test_it_crouches_in_place_then_flies_to_the_circle() -> void:
	var w := _world()
	_until_state(w, STATE.TELEGRAPH, _jump)
	var x := w.boss.x
	var z := w.boss.z
	var warned := _until_state(w, STATE.JUMP, _jump)
	assert_almost_eq(warned / 60.0, 1.3, 0.03)
	assert_almost_eq(w.boss.prev_x, x, 1e-5, "did not move while warning")
	assert_almost_eq(w.boss.prev_z, z, 1e-5)
	var flight := _until_state(w, STATE.RECOVER, _jump)
	assert_almost_eq(flight / 60.0, 0.6, 0.03)
	assert_almost_eq(w.boss.x, w.boss.target_x, 1e-4)
	assert_almost_eq(w.boss.z, w.boss.target_z, 1e-4)


func test_it_lands_exactly_once() -> void:
	var w := _world({}, 11)
	var guarded := SimTestKit.input(0.0, 0, true)
	guarded.boss_attack = BossAttack.Force.JUMP
	_until_state(w, STATE.TELEGRAPH, guarded)
	SimTestKit.drain(w)
	var landings := 0
	for k in SimTestKit.seconds(2.5):
		w.step(_jump if w.boss.state == STATE.JUMP else guarded)
		landings += SimTestKit.drain(w).count_of(SimEventBuffer.Kind.BOSS_JUMP_LANDED)
		if w.boss.state == STATE.REST:
			break
	assert_eq(landings, 1)


func test_only_soldiers_inside_the_circle_fall_nearest_first() -> void:
	var w := _world({}, 59)
	_until_state(w, STATE.JUMP, _jump)
	var st := SimTestKit.state(w)
	var centre := Vector2(w.boss.target_x, w.boss.target_z)
	var before_x := w.soldier_x
	var before_z := w.soldier_z
	var before_hp := w.soldier_hp
	# Step the landing by hand so the knocked-out soldiers are still in the store to inspect.
	while w.boss.state == STATE.JUMP:
		before_x = w.soldier_x
		before_z = w.soldier_z
		before_hp = w.soldier_hp
		BossSim.run(st)
	var hp := w.soldier_hp
	var fell_far := 0.0
	var stood_near := INF
	var fell := 0
	for i in hp.size():
		var d := Vector2(before_x[i], before_z[i]).distance_to(centre)
		if before_hp[i] > 0.0 and hp[i] <= 0.0:
			fell += 1
			assert_lte(d, 1.8 + 0.2 + 1e-4, "only inside the circle")
			fell_far = maxf(fell_far, d)
		elif hp[i] > 0.0 and d <= 2.0:
			stood_near = minf(stood_near, d)
	assert_eq(fell, 12, "floor(60 x 0.2): the circle holds more")
	assert_lte(fell_far, stood_near + 1e-4, "nearest first")


func test_outside_the_circle_nobody_falls() -> void:
	var w := _world({}, 3)
	_until_state(w, STATE.TELEGRAPH, _jump)
	# The circle reaches 2 m around the squad; step 3 m aside within the 1.3 s warning.
	var away := SimTestKit.input(3.0 / 40.0)
	away.boss_attack = BossAttack.Force.JUMP
	SimTestKit.run(w, 40, away)
	_until_state(w, STATE.RECOVER, _jump)
	assert_eq(w.soldier_total, 4)


func test_a_small_squad_inside_loses_at_least_one() -> void:
	var w := _world({}, 1)
	_until_state(w, STATE.RECOVER, _jump)
	assert_eq(w.soldier_total, 1, "floor(2 x 0.2) is 0, but one falls")


func test_invincible_soldiers_shrug_off_a_landing() -> void:
	var w := _world({}, 11)
	var guarded := SimTestKit.input(0.0, 0, true)
	guarded.boss_attack = BossAttack.Force.JUMP
	_until_state(w, STATE.RECOVER, guarded)
	assert_eq(w.soldier_total, 12)


func test_against_a_wall_the_body_still_lands_on_the_lane() -> void:
	var w := _world()
	var left := SimTestKit.input(-0.2)
	left.boss_attack = BossAttack.Force.JUMP
	left.invincible = true
	SimTestKit.run(w, 60, left)
	assert_lt(w.squad_x, -4.0, "hugging the left wall")
	_until_state(w, STATE.TELEGRAPH, left)
	assert_almost_eq(w.boss.target_x, -3.5, 1e-4, "half lane less half the body")
	_until_state(w, STATE.RECOVER, left)
	assert_gte(w.boss.x - w.boss.width * 0.5, -4.5 - 1e-4)


func test_it_can_be_hit_in_the_air() -> void:
	var w := _world({"units.units.0.damage": 10, "units.units.0.range": 30.0}, 5)
	var guarded := SimTestKit.input(0.0, 0, true)
	guarded.boss_attack = BossAttack.Force.JUMP
	_until_state(w, STATE.JUMP, guarded)
	var hp := w.boss.hp
	_until_state(w, STATE.RECOVER, guarded)
	assert_lt(w.boss.hp, hp, "no invulnerable flight")


func test_killing_it_mid_warning_cancels_the_jump() -> void:
	var w := _world({}, 11)
	_until_state(w, STATE.TELEGRAPH, _jump)
	SimTestKit.drain(w)
	BossSim.damage(SimTestKit.state(w), 900.0, 0.0, 0.0)
	var ev := SimTestKit.drain(w)
	assert_gte(_find(ev, SimEventBuffer.Kind.BOSS_ATTACK_CANCELLED), 0)
	assert_false(w.boss.attacking, "nothing left to land")
	SimTestKit.run(w, SimTestKit.seconds(3.0), _jump)
	assert_eq(w.phase, SimWorld.Phase.WON)
	assert_eq(w.soldier_total, 12, "the warned jump never landed")


func test_killing_it_mid_air_cancels_the_landing() -> void:
	var w := _world({}, 11)
	_until_state(w, STATE.JUMP, _jump)
	BossSim.damage(SimTestKit.state(w), 900.0, 0.0, 0.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0), _jump)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.BOSS_JUMP_LANDED), 0)
	assert_eq(w.soldier_total, 12)


func test_a_phase_change_mid_warning_keeps_the_warned_circle() -> void:
	var w := _world()
	var guarded := SimTestKit.input(0.0, 0, true)
	guarded.boss_attack = BossAttack.Force.JUMP
	_until_state(w, STATE.TELEGRAPH, guarded)
	var left := w.boss.telegraph_left
	BossSim.damage(SimTestKit.state(w), 500.0, 0.0, 0.0)
	assert_eq(w.boss.phase, 1)
	assert_almost_eq(w.boss.jump_radius, 1.8, 1e-5, "not the new phase's 2.0 m")
	assert_almost_eq(w.boss.attack_hit_ratio, 0.2, 1e-5)
	assert_eq(w.boss.telegraph_left, left, "the warning's length does not change")
	_until_state(w, STATE.REST, guarded)
	_until_state(w, STATE.TELEGRAPH, guarded, 2000)
	assert_almost_eq(w.boss.jump_radius, 2.0, 1e-5, "the next jump uses the new phase")
	assert_almost_eq(w.boss.telegraph_total, 1.0, 1e-5)
