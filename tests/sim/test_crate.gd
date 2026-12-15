extends GutTest
## Supply crates (P3-9, D21, ARCHITECTURE.md 4.10): crates on the lane block bullets and pay
## their reward the moment they break; an unbroken crate scrolls away with nothing.

const LEVEL := "levels.levels.0."


func _world(overrides: Dictionary = {}) -> SimWorld:
	return SimTestKit.world(overrides)


func _put_crate(w: SimWorld, reward: int, amount: float, hp: float, z: float = -4.0) -> int:
	return SimTestKit.state(w).crates.add(0.0, z, hp, reward, amount)


func test_crates_arrive_on_the_level_schedule() -> void:
	var w := _world(
		{LEVEL + "crates.count": 2, LEVEL + "crates.first_at": 1.0, LEVEL + "crates.interval": 2.0}
	)
	SimTestKit.run(w, SimTestKit.seconds(0.95))
	assert_eq(w.crates.count, 0)
	SimTestKit.run(w, SimTestKit.seconds(0.1))
	assert_eq(w.crates.count, 1)
	assert_almost_eq(w.crates.z[0], -30.0, 1e-4, "at battle.spawn_z")
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.crates.count, 2)
	SimTestKit.run(w, SimTestKit.seconds(5.0))
	assert_eq(w.crates.count, 2, "count crates and no more")


func test_a_new_crate_has_hp_seconds_of_expected_power() -> void:
	var w := _world({LEVEL + "crates.count": 1, LEVEL + "crates.first_at": 0.0})
	w.step(SimTestKit.input())
	# hp_seconds 2 x expected power 90.
	assert_almost_eq(w.crates.hp[0], 180.0, 1e-3)
	assert_eq(w.crates.max_hp[0], w.crates.hp[0])
	assert_lte(absf(w.crates.x[0]) + w.crates.width * 0.5, 4.5 + 1e-4, "inside the lane")


func test_a_crate_blocks_bullets_meant_for_the_enemy_behind_it() -> void:
	var w := _world({"enemies.enemies.0.speed": 0.0, "battle.arena.spawn_z": -8.0})
	w.step(SimTestKit.input(0.0, 1))
	_put_crate(w, CrateReward.Kind.COUNT, 3.0, 100000.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.enemy_hp[0], 30.0, "the crate took every bullet")
	assert_lt(w.crates.hp[0], 100000.0)


func test_breaking_a_count_crate_adds_soldiers_at_once() -> void:
	var w := _world()
	_put_crate(w, CrateReward.Kind.COUNT, 3.0, 15.0)
	var steps := SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.soldier_total > 1)
	assert_gt(steps, 0)
	assert_eq(w.soldier_total, 4)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.CRATE_BROKEN), 1)
	SimTestKit.run(w, 2)
	assert_eq(w.crates.count, 0, "a broken crate leaves the lane")


func test_an_unbroken_crate_scrolls_away_with_nothing() -> void:
	var w := _world({"units.units.0.damage": 0, "battle.arena.scroll_speed": 6.0})
	_put_crate(w, CrateReward.Kind.COUNT, 3.0, 100.0, 25.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.crates.count, 0, "gone past despawn_z")
	assert_eq(w.soldier_total, 1)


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


func test_crates_are_cleared_for_the_boss() -> void:
	var w := _world({LEVEL + "crates.count": 1, LEVEL + "crates.first_at": 0.0})
	w.step(SimTestKit.input())
	assert_eq(w.crates.count, 1)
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
