extends GutTest
## The boss's movement between attacks (P4-A, ARCHITECTURE.md 4.13, D25): it closes in on the army
## a step at a time but never nearer than near_gap, strafes smoothly within the lane, holds between
## moves, backs off to a middle distance after an attack, and can be hit all the while.
## Test boss (SimTestKit.boss_moves): 2 x 1 m, home z -10 (front 9.5 m from the army), steps of
## 1.5-3 m down to 2 m, strafe 2 m/s (3 m/s in phase 1) at 4 m/s^2 within |x| <= 3.5.

const STATE := BossSim.State
const MOVE := BossMotion.Move
const LIMIT := 3.5

var _guarded := SimTestKit.input(0.0, 0, true)


func _world(overrides: Dictionary = {}, extra: int = 0, run_seed: int = 1) -> SimWorld:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o.merge(overrides, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, run_seed, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


## A fight that never attacks in the test's time, so only the movement shows.
func _calm_world(overrides: Dictionary = {}, extra: int = 0) -> SimWorld:
	var o := {"bosses.bosses.0.first_cooldown": 60.0}
	o.merge(overrides, true)
	return _world(o, extra)


func _front_gap(w: SimWorld) -> float:
	return -(w.boss.z + w.boss.depth * 0.5)


func test_after_walking_in_it_closes_in_on_the_army() -> void:
	var w := _calm_world()
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.move_state != MOVE.ENTER)
	var entered := _front_gap(w)
	assert_almost_eq(entered, 9.5, 1e-3)
	SimTestKit.run(w, SimTestKit.seconds(3.0), _guarded)
	assert_lt(_front_gap(w), entered - 1.4, "a visible step closer within 3 s")


func test_it_closes_in_step_by_step_but_never_nearer_than_near_gap() -> void:
	var w := _calm_world()
	var gaps := PackedFloat32Array()
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		if w.boss.move_state != MOVE.ENTER:
			assert_gte(_front_gap(w), 2.0 - 1e-3, "never inside near_gap")
			if gaps.is_empty() or gaps[gaps.size() - 1] != w.boss.gap:
				gaps.append(w.boss.gap)
	assert_gt(gaps.size(), 2, "several steps, not one walk")
	for k in range(1, gaps.size()):
		assert_lte(gaps[k], gaps[k - 1], "each step only closes in")
	assert_almost_eq(gaps[gaps.size() - 1], 2.0, 1e-4, "ends at near_gap")


func test_the_gap_counts_from_the_foremost_soldier() -> void:
	var w := _calm_world({}, 5)
	var st := SimTestKit.state(w)
	for k in SimTestKit.seconds(20.0):
		# A soldier that has run ahead of the formation (one landing, say) sets the army's front.
		st.soldiers.offset_z[0] = -3.0
		st.soldiers.pos_z[0] = -3.0
		w.step(_guarded)
	# The soldier walks one step (4 m/s) back towards its slot before the boss looks.
	assert_almost_eq(w.boss.z + w.boss.depth * 0.5, -3.0 - 2.0, 0.1)


func test_it_strafes_within_the_lane_and_really_moves() -> void:
	var w := _calm_world()
	var low := INF
	var high := -INF
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		assert_lte(absf(w.boss.x), LIMIT + 1e-4, "body inside the lane")
		low = minf(low, w.boss.x)
		high = maxf(high, w.boss.x)
	assert_gt(high - low, 3.0, "crosses a good part of the lane")


func test_the_strafe_eases_in_and_out_without_teleporting() -> void:
	var w := _calm_world()
	var vx := 0.0
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		var dx := w.boss.x - w.boss.prev_x
		assert_lte(absf(dx), 2.0 / 60.0 + 1e-5, "no faster than strafe_speed")
		assert_lte(absf(w.boss.vx - vx), 4.0 / 60.0 + 1e-5, "no faster than strafe_accel")
		vx = w.boss.vx


func test_it_never_turns_around_mid_move() -> void:
	# No jitter: the boss only changes direction after it has stopped and held.
	var w := _calm_world()
	var last_sign := 0.0
	for k in SimTestKit.seconds(30.0):
		w.step(_guarded)
		var s := signf(w.boss.vx)
		if s != 0.0 and last_sign != 0.0:
			assert_eq(s, last_sign, "reversed without stopping")
		last_sign = s


func test_it_holds_between_moves() -> void:
	var w := _calm_world()
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.move_state == MOVE.WALK)
	var holds := 0
	var held := 0
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		if w.boss.move_state == MOVE.HOLD:
			held += 1
		elif held > 0:
			holds += 1
			assert_gte(held, SimTestKit.seconds(0.3) - 1, "at least hold_min")
			held = 0
	assert_gt(holds, 2)


func test_phase_two_strafes_faster() -> void:
	var w := _calm_world()
	BossSim.damage(SimTestKit.state(w), 500.0, 0.0, 0.0)
	var fastest := 0.0
	for k in SimTestKit.seconds(20.0):
		w.step(_guarded)
		fastest = maxf(fastest, absf(w.boss.vx))
	assert_gt(fastest, 2.5)
	assert_lte(fastest, 3.0 + 1e-4)


func test_after_an_attack_it_backs_off_to_a_middle_distance_not_home() -> void:
	var w := _world({"bosses.bosses.0.first_cooldown": 0.2})
	_until(w, func(x: SimWorld) -> bool: return x.boss.state == STATE.RECOVER)
	_until(w, func(x: SimWorld) -> bool: return x.boss.state == STATE.REST)
	assert_between(w.boss.gap, 3.0, 5.0, "retreat range")
	_until(w, func(x: SimWorld) -> bool: return x.boss.move_state == MOVE.HOLD)
	assert_between(_front_gap(w), 3.0 - 1e-3, 5.0 + 1e-3, "stands at the middle distance")
	assert_lt(_front_gap(w), 9.5, "not back home")


func test_moving_itself_never_hurts_anyone() -> void:
	var w := _calm_world({}, 49)
	SimTestKit.run(w, SimTestKit.seconds(20.0))
	assert_eq(w.soldier_total, 50)


func test_the_hold_command_keeps_it_still_between_attacks() -> void:
	var w := _calm_world()
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.move_state != MOVE.ENTER)
	var hold := SimTestKit.input(0.0, 0, true)
	hold.boss_hold = true
	var x := w.boss.x
	var z := w.boss.z
	SimTestKit.run(w, SimTestKit.seconds(5.0), hold)
	assert_eq(w.boss.x, x)
	assert_eq(w.boss.z, z)


func test_bullets_hit_it_while_it_strafes() -> void:
	var w := _calm_world({"units.units.0.damage": 10, "units.units.0.range": 30.0})
	var hp := w.boss.hp
	var moving_hits := 0
	for k in SimTestKit.seconds(10.0):
		w.step(SimInput.new())
		if absf(w.boss.vx) > 0.5 and w.boss.hp < hp:
			moving_hits += 1
		hp = w.boss.hp
	assert_gt(moving_hits, 0, "hit while moving sideways")


func _until(w: SimWorld, cond: Callable) -> void:
	for k in SimTestKit.seconds(10.0):
		if cond.call(w):
			return
		w.step(_guarded)
	fail_test("condition never met")
