extends GutTest
## Barrel rows (P3-13, D23, ARCHITECTURE.md 4.11): a row of barrels spans the lane, blocks
## bullets and kills the soldiers that run into an unbroken barrel; a broken barrel pays its reward
## at once (soldiers, a weapon upgrade or a short boost). Test data: rows of 3 barrels of 10 hit
## points with 0.25 m gaps, 1 m deep, no rewards unless a test adds them. Weapon tier 1 doubles
## fire rate and damage.

const LEVEL := "levels.levels.0."


func _world(overrides: Dictionary = {}, soldiers: int = 1) -> SimWorld:
	return SimTestKit.world(overrides, RunConfig.Mode.BATTLE, 1, soldiers - 1)


## A barrel of half-width 0.5 at (x, z).
func _put_crate(
	w: SimWorld, reward: int, amount: float, hp: float, z: float = -4.0, x: float = 0.0
) -> int:
	return SimTestKit.state(w).crates.add(x, 0.5, z, hp, reward, amount)


func test_barrel_rows_arrive_on_the_level_schedule_and_span_the_lane() -> void:
	var w := _world(
		{
			LEVEL + "barrel_rows.count": 2,
			LEVEL + "barrel_rows.first_at": 1.0,
			LEVEL + "barrel_rows.interval": 2.0,
		}
	)
	SimTestKit.run(w, SimTestKit.seconds(0.95))
	assert_eq(w.crates.count, 0)
	SimTestKit.run(w, SimTestKit.seconds(0.1))
	assert_eq(w.crates.count, 3)
	var xs := Array(w.crates.x)
	xs.sort()
	var half := w.crates.half_width[0]
	assert_almost_eq(xs[0] - half, -4.5 + 0.125, 1e-4, "half a gap from the lane edge")
	assert_almost_eq(xs[1] - xs[0] - 2.0 * half, 0.25, 1e-4, "a gap narrower than a soldier")
	assert_almost_eq(w.crates.z[0], -30.0, 1e-4, "at battle.spawn_z")
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.crates.count, 6)


func test_a_row_due_before_the_start_is_already_on_its_way() -> void:
	# first_at -2 s with the test scroll of 0 m/s: nothing to make up. With 5 m/s, 10 m closer.
	var w := _world(
		{
			"battle.arena.scroll_speed": 5.0,
			LEVEL + "barrel_rows.count": 1,
			LEVEL + "barrel_rows.first_at": -2.0,
		}
	)
	w.step(SimTestKit.input())
	# Placed 2 s + one step along, then moved with the scroll in the same step.
	assert_almost_eq(w.crates.z[0], -30.0 + 5.0 * (2.0 + 2.0 / 60.0), 0.01)


func test_a_barrel_has_hp_base_times_hp_scale() -> void:
	var w := _world({LEVEL + "barrel_rows.count": 1, LEVEL + "end_power": 900.0})
	w.step(SimTestKit.input())
	assert_almost_eq(w.crates.hp[0], 10.0, 0.05, "p = 0: hp_base")
	assert_eq(w.crates.max_hp[0], w.crates.hp[0])


func test_a_barrel_blocks_bullets_meant_for_the_enemy_behind_it() -> void:
	var w := _world({"enemies.enemies.0.speed": 0.0, "battle.arena.spawn_z": -8.0})
	w.step(SimTestKit.input(0.0, 1))
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 100000.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.enemy_hp[0], 30.0, "the barrel took every bullet")
	assert_lt(w.crates.hp[0], 100000.0)


func test_bullets_aimed_at_the_gap_between_two_barrels_still_hit_one() -> void:
	# The gap only keeps soldiers from slipping through; to bullets a row is a solid wall, or a
	# soldier lined up with a gap would shoot past the row it is about to run into.
	var w := _world()
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1000.0, -4.0, -0.625)
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1000.0, -4.0, 0.625)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.soldier_x[0], 0.0, "lined up with the gap")
	assert_lt(w.crates.hp[0] + w.crates.hp[1], 2000.0)


func test_soldiers_that_run_into_an_unbroken_barrel_fall() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0, "units.units.0.damage": 0})
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1000.0, -2.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.soldier_total, 0)
	assert_eq(w.phase, SimWorld.Phase.LOST)


func test_a_barrel_beside_the_squad_hurts_nobody() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0, "units.units.0.damage": 0})
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1000.0, -2.0, 1.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.soldier_total, 1, "0.5 m half-width at x = 1 leaves the soldier at 0 alone")


func test_invincible_soldiers_pass_an_unbroken_barrel() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0, "units.units.0.damage": 0}, 9)
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1000.0, -2.0)
	SimTestKit.run(w, SimTestKit.seconds(6.0), SimTestKit.input(0.0, 0, true))
	assert_eq(w.soldier_total, 9)


func test_a_broken_barrel_is_harmless() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0}, 9)
	_put_crate(w, CrateReward.Kind.NONE, 0.0, 1.0, -6.0)
	SimTestKit.run(w, SimTestKit.seconds(6.0))
	assert_eq(w.soldier_total, 9)


func test_breaking_a_count_barrel_adds_soldiers_at_once() -> void:
	var w := _world()
	_put_crate(w, CrateReward.Kind.COUNT, 3.0, 15.0)
	var steps := SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.soldier_total > 1)
	assert_gt(steps, 0)
	assert_eq(w.soldier_total, 4)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.CRATE_BROKEN), 1)
	SimTestKit.run(w, 2)
	assert_eq(w.crates.count, 0, "a broken barrel leaves the lane")


func test_a_weapon_barrel_raises_the_weapon_tier() -> void:
	var w := _world()
	assert_eq(w.weapon_tier, 0)
	var power := w.power
	_put_crate(w, CrateReward.Kind.WEAPON, 1.0, 1.0)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.weapon_tier > 0)
	assert_eq(w.weapon_tier, 1)
	assert_almost_eq(w.power, power * 4.0, 1e-3, "tier 1: twice the rate, twice the damage")
	SimTestKit.run(w, SimTestKit.seconds(0.6))
	var st := SimTestKit.state(w)
	var last := st.projectiles.count - 1
	assert_almost_eq(st.projectiles.damage[last], 20.0, 1e-4)
	assert_eq(st.projectiles.look[last], 1, "bullets take the tier's look")


func test_the_weapon_tier_stops_at_the_top() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	for k in 5:
		CrateSim.raise_weapon(st)
	assert_eq(w.weapon_tier, 1, "the test data has two tiers")


func test_early_rows_always_carry_rewards() -> void:
	var w := _world(
		{
			LEVEL + "barrel_rows.count": 3,
			LEVEL + "barrel_rows.first_at": 0.0,
			LEVEL + "barrel_rows.interval": 1.0,
			"obstacles.barrels.early_rows": 1,
		}
	)
	w.step(SimTestKit.input())
	for k in w.crates.count:
		assert_ne(w.crates.reward[k], CrateReward.Kind.NONE, "row 0 is an early row")
	SimTestKit.run(w, SimTestKit.seconds(2.1))
	var none := 0
	for k in w.crates.count:
		if w.crates.reward[k] == CrateReward.Kind.NONE:
			none += 1
	assert_eq(none, 6, "reward_chance 0 for the later rows")


func test_a_count_reward_is_ratio_times_the_head_count() -> void:
	# 20 soldiers, ratio 0.5: +10.
	var w := _world(
		{
			LEVEL + "barrel_rows.count": 1,
			LEVEL + "barrel_rows.first_at": 0.0,
			"obstacles.barrels.reward_chance": 1.0,
		},
		20
	)
	w.step(SimTestKit.input())
	assert_eq(w.crates.reward[0], CrateReward.Kind.COUNT)
	assert_eq(w.crates.amount[0], 10.0)


func test_a_spd_crate_speeds_up_fire_for_a_while() -> void:
	var w := _world()
	_put_crate(w, CrateReward.Kind.SPD, 0.5, 1.0)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.buff_spd > 0.0)
	assert_eq(w.buff_spd, 0.5)
	assert_almost_eq(w.buff_spd_left, 6.0, 0.05)
	var shots := w.shots_fired
	SimTestKit.run(w, SimTestKit.seconds(4.0))
	# 2 shots a second x 1.5 for 4 s.
	assert_almost_eq(float(w.shots_fired - shots), 12.0, 1.0)
	assert_almost_eq(w.power, 20.0 * 1.5, 1e-3, "power counts the buff")
	SimTestKit.run(w, SimTestKit.seconds(2.1))
	assert_eq(w.buff_spd, 0.0, "it wears off")


func test_an_atk_crate_raises_damage_for_a_while() -> void:
	var w := _world()
	_put_crate(w, CrateReward.Kind.ATK, 0.5, 1.0)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.buff_atk > 0.0)
	SimTestKit.run(w, SimTestKit.seconds(0.6))
	var st := SimTestKit.state(w)
	assert_gt(st.projectiles.count, 0)
	assert_almost_eq(st.projectiles.damage[st.projectiles.count - 1], 15.0, 1e-4)


func test_a_second_buff_of_the_same_kind_keeps_the_larger_and_restarts() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	CrateSim.give_buff(st, CrateReward.Kind.ATK, 0.5, 6.0)
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	CrateSim.give_buff(st, CrateReward.Kind.ATK, 0.3, 6.0)
	assert_eq(w.buff_atk, 0.5, "not stacked")
	assert_almost_eq(w.buff_atk_left, 6.0, 1e-4)


func test_barrels_are_cleared_for_the_boss() -> void:
	var w := _world({LEVEL + "barrel_rows.count": 1, LEVEL + "barrel_rows.first_at": 0.0})
	w.step(SimTestKit.input())
	assert_eq(w.crates.count, 3)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	assert_eq(w.crates.count, 0)


func test_a_crate_boost_does_not_make_new_growth_gates_dearer() -> void:
	# The boost lasts 6 s, a gate made now arrives ~20 s later; its cost must not lock the boost in.
	# 21 rifles (420 power) are well above reference_power 90, so the army factor is in play.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 20)
	var st := SimTestKit.state(w)
	var before := GateRowSim.level_hp(st, 10)
	var power := w.power
	CrateSim.give_buff(st, CrateReward.Kind.ATK, 0.5, 6.0)
	CrateSim.give_buff(st, CrateReward.Kind.SPD, 0.5, 6.0)
	assert_gt(w.power, power, "the boost does raise the HUD power")
	assert_eq(GateRowSim.level_hp(st, 10), before)
