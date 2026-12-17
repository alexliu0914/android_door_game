extends GutTest
## The boss tracking the squad between attacks (P4-A2, ARCHITECTURE.md 4.15): each leg heads for the
## squad plus a small offset, re-aims while the squad drifts past the deadband (not for small
## sways), stays in the lane and never comes nearer than near_gap. The squad (4 m/s and more) can
## always outrun it. Test boss (SimTestKit.boss_moves plus track): strafe 2 m/s (3 in phase 1),
## within |x| <= 3.5.

const MOVE := BossMotion.Move
const LIMIT := 3.5
const OFFSET := 1.0
const DEADBAND := 0.6


func _world(extra: int = 0) -> SimWorld:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o["bosses.bosses.0.first_cooldown"] = 60.0
	o["bosses.bosses.0.motion"]["track"] = {
		"offset": OFFSET, "deadband": DEADBAND, "retarget_min": 0.25
	}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.move_state != MOVE.ENTER)
	return w


## Moves the squad towards x at `speed` m/s for one step.
func _toward(w: SimWorld, x: float, speed: float = 4.0) -> void:
	var step := clampf(x - w.squad_x, -speed / 60.0, speed / 60.0)
	w.step(SimTestKit.input(step, 0, true))


func test_it_follows_the_squad_across_the_lane() -> void:
	var w := _world()
	for k in SimTestKit.seconds(2.0):
		_toward(w, 3.0)
	for k in SimTestKit.seconds(5.0):
		_toward(w, 3.0)
	assert_almost_eq(w.squad_x, 3.0, 1e-3)
	var goal := SimTestKit.state(w).boss_goal_x
	assert_lte(absf(goal - minf(w.squad_x, LIMIT)), OFFSET + DEADBAND + 1e-3, "aims at the squad")
	assert_gt(w.boss.x, 1.5, "and really went over")


func test_small_sways_never_re_aim_it_mid_walk() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	var re_aims := 0
	var goal := st.boss_goal_x
	var moving := w.boss.move_state
	for k in SimTestKit.seconds(12.0):
		var sway := 0.25 * signf(sin(k * 0.4))
		_toward(w, sway, 8.0)
		if w.boss.move_state == MOVE.WALK and moving == MOVE.WALK and st.boss_goal_x != goal:
			re_aims += 1
		goal = st.boss_goal_x
		moving = w.boss.move_state
	assert_eq(re_aims, 0, "sways inside the deadband keep the goal")


func test_it_re_aims_mid_walk_when_the_squad_moves_away() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.move_state == MOVE.WALK)
	var before := st.boss_goal_x
	for k in SimTestKit.seconds(0.5):
		_toward(w, -3.0, 8.0)
	assert_eq(w.boss.move_state, MOVE.WALK, "still the same walk")
	assert_lt(st.boss_goal_x, before - DEADBAND, "follows a real move at once")


func test_the_squad_can_shake_it_off() -> void:
	var w := _world()
	for k in SimTestKit.seconds(3.0):
		_toward(w, -3.0)
	var widest := 0.0
	for k in SimTestKit.seconds(1.6):
		_toward(w, 3.0)
		widest = maxf(widest, absf(w.boss.x - w.squad_x))
		assert_lte(absf(w.boss.vx), 2.0 + 1e-4, "never faster than strafe_speed")
	assert_gt(widest, 2.5, "a squad running across leaves the boss behind")


func test_it_stays_in_the_lane_tracking_a_squad_at_the_wall() -> void:
	var w := _world()
	for k in SimTestKit.seconds(10.0):
		_toward(w, 10.0)
		assert_lte(absf(w.boss.x), LIMIT + 1e-4)
	assert_almost_eq(w.boss.x, LIMIT, OFFSET + 1e-3, "close to the wall the squad hugs")


func test_tracking_never_brings_it_nearer_than_near_gap() -> void:
	var w := _world(30)
	for k in SimTestKit.seconds(20.0):
		_toward(w, 3.0 * sin(k / 90.0))
		assert_gte(-(w.boss.z + w.boss.depth * 0.5), 2.0 - 1e-3)
	assert_eq(w.soldier_total, 31, "moving never hurts anyone")
