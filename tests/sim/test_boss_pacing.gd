extends GutTest
## Boss pacing (D24, ARCHITECTURE.md 4.12): a quick entry, a short first rest, hit points that
## follow the army's power only partly and within bounds, and an enrage whose warned strip widens
## so a small army cannot dodge forever. Test boss: home z -10, 10 m/s in, phase 0 rests 2 s and
## warns 1 s on a 2 m strip; enrage after 10 s over 10 s.

const BOSS_STATE := BossSim.State
const LEVEL_BOSS := "levels.levels.0.boss"

## The input every step uses; _lasting_world makes it invincible.
var _each := SimInput.new()


func before_each() -> void:
	_each = SimInput.new()


func _boss_world(overrides: Dictionary = {}, extra_soldiers: int = 0) -> SimWorld:
	var o := {"units.units.0.damage": 0}
	o.merge(overrides, true)
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra_soldiers)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


## A squad the charges cannot knock out, so the fight runs on through several attacks.
func _lasting_world(overrides: Dictionary) -> SimWorld:
	_each.invincible = true
	return _boss_world(overrides)


func _seconds_until(w: SimWorld, state: int, limit: int = 3000) -> float:
	for k in limit:
		if w.boss.state == state:
			return k * SimState.DT
		w.step(_each)
	return -1.0


func test_the_first_warning_comes_after_first_cooldown_not_the_phase_rest() -> void:
	var w := _boss_world({"bosses.bosses.0.first_cooldown": 0.5})
	var entering := _seconds_until(w, BOSS_STATE.REST)
	var resting := _seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_almost_eq(entering, 2.0, 0.05, "20 m from the spawn line at 10 m/s")
	assert_almost_eq(resting, 0.5, 0.05, "first_cooldown, not the 2 s phase rest")


func test_later_rests_use_the_phase_cooldown() -> void:
	var w := _lasting_world({"bosses.bosses.0.first_cooldown": 0.5})
	_seconds_until(w, BOSS_STATE.RECOVER)
	_seconds_until(w, BOSS_STATE.REST)
	assert_almost_eq(_seconds_until(w, BOSS_STATE.TELEGRAPH), 2.0, 0.05)


func test_every_warning_counts_as_an_attack() -> void:
	var w := _lasting_world({"bosses.bosses.0.first_cooldown": 0.1})
	assert_eq(w.boss.attacks, 0)
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_eq(w.boss.attacks, 1)
	_seconds_until(w, BOSS_STATE.RECOVER)
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_eq(w.boss.attacks, 2)


func test_hit_points_follow_the_army_power_partly() -> void:
	# end_power 90, ttk 10, exponent 0.5: an army of 4 x 90 power gets 10 x sqrt(4) = 20 s worth.
	var o := {
		"units.units.0.damage": 10,
		LEVEL_BOSS + ".power_exponent": 0.5,
	}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 0)
	var power := ArmyOps.lasting_power(SimTestKit.state(w))
	var expected := 90.0 * 10.0 * sqrt(power / 90.0)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	assert_almost_eq(w.boss.max_hp, expected, expected * 1e-4)


func test_hit_points_stay_within_min_and_max_ttk() -> void:
	var low := _boss_world({LEVEL_BOSS + ".power_exponent": 1.0, LEVEL_BOSS + ".min_ttk": 4.0})
	assert_almost_eq(low.boss.max_hp, 90.0 * 4.0, 0.01, "a powerless army: the min_ttk floor")
	var high := SimTestKit.world(
		{LEVEL_BOSS + ".power_exponent": 1.0, LEVEL_BOSS + ".max_ttk": 12.0},
		RunConfig.Mode.BATTLE,
		1,
		99
	)
	var input := SimInput.new()
	input.skip_to_boss = true
	high.step(input)
	assert_almost_eq(high.boss.max_hp, 90.0 * 12.0, 0.01, "a big army: the max_ttk cap")


func test_the_enraged_strip_widens_to_enrage_strip_width() -> void:
	var w := _lasting_world(
		{"bosses.bosses.0.enrage.strip_width": 9.0, "bosses.bosses.0.first_cooldown": 0.1}
	)
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_almost_eq(w.boss.strip_width, 2.0, 1e-4, "not enraged yet")
	# Past after + ramp = 20 s the strip spans the whole 9 m lane.
	for k in roundi(21.0 / SimState.DT):
		w.step(_each)
	_seconds_until(w, BOSS_STATE.RECOVER)
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_almost_eq(w.boss.strip_width, 9.0, 1e-4)


func test_a_full_width_strip_cannot_be_dodged() -> void:
	var w := _boss_world(
		{
			"bosses.bosses.0.enrage.strip_width": 9.0,
			"bosses.bosses.0.enrage.after": 0.0,
			"bosses.bosses.0.enrage.ramp": 0.1,
		},
		7
	)
	var start := w.soldier_total
	var left := SimInput.new()
	left.lateral = -1.0
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	for k in 600:
		w.step(left)
		if w.boss.state == BOSS_STATE.RECOVER:
			break
	assert_lt(w.soldier_total, start, "the squad at the wall is still inside the strip")


func test_an_enraged_charge_takes_up_to_enrage_hit_ratio() -> void:
	# 20 soldiers on a lane-wide strip: phase 0 takes a quarter (5), fully enraged 0.6 takes 12.
	var o := {
		"bosses.bosses.0.enrage.strip_width": 9.0,
		"bosses.bosses.0.enrage.hit_ratio": 0.6,
		"bosses.bosses.0.enrage.after": 0.0,
		"bosses.bosses.0.enrage.ramp": 0.1,
	}
	var w := _boss_world(o, 19)
	var start := w.soldier_total
	_seconds_until(w, BOSS_STATE.RECOVER)
	assert_eq(start - w.soldier_total, 12)


func test_a_lane_wide_strip_is_aimed_to_cover_the_whole_lane_from_the_wall() -> void:
	# The squad hugs the right wall; a 9 m strip aimed at it must still span the 9 m lane.
	var w := _lasting_world(
		{
			"bosses.bosses.0.enrage.strip_width": 9.0,
			"bosses.bosses.0.enrage.after": 0.0,
			"bosses.bosses.0.enrage.ramp": 0.1,
		}
	)
	_each.lateral = 1.0
	_seconds_until(w, BOSS_STATE.TELEGRAPH)
	assert_gt(w.squad_x, 3.0, "the squad is at the wall")
	var half := w.boss.strip_width * 0.5
	assert_almost_eq(w.boss.target_x - half, -4.5, 1e-4)
	assert_almost_eq(w.boss.target_x + half, 4.5, 1e-4)
