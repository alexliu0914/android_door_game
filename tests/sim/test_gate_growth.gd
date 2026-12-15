extends GutTest
## Growth gates (ARCHITECTURE.md 4.9, GAME_BALANCE 5.3, D20): they eat bullets, rise a level per
## level_hp of damage (one step of the value each) and stop eating at the top. Test rifle: 10
## damage, 2 shots per second, range 10 m. The dummy enemy is stationary, unkillable and harmless.

const COUNT := GateEffect.Kind.COUNT
const LEVEL_HP := 30.0
const BASE := {
	"enemies.enemies.0.speed": 0.0,
	"enemies.enemies.0.hp": 1000000.0,
	"enemies.enemies.0.melee_dps": 0.0,
}


func _arena(enemy_z: float, extra: Dictionary = {}) -> SimWorld:
	var o := BASE.duplicate()
	o["battle.arena.spawn_z"] = enemy_z
	o.merge(extra, true)
	var w := SimTestKit.world(o)
	w.step(SimTestKit.input(0.0, 1))
	return w


func _enemy_hp(w: SimWorld) -> float:
	return w.enemy_hp[0]


func test_bullets_are_eaten_and_their_damage_raises_the_gate() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 3, LEVEL_HP, -4.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	var st := SimTestKit.state(w)
	var shots := w.shots_fired - w.projectile_count
	assert_gt(shots, 0)
	assert_almost_eq(
		st.gates.level[g] * LEVEL_HP + st.gates.damage[g],
		10.0 * shots,
		1e-3,
		"every eaten bullet's damage is in the gate"
	)
	assert_eq(_enemy_hp(w), 1000000.0, "nothing got through to the enemy")


func test_a_level_is_gained_every_level_hp() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 4, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	GateSim.feed(st, g, 29.5)
	assert_eq(st.gates.level[g], 0)
	assert_eq(w.gate_progress[0], 0.0, "progress is the fill of the whole gate, not of a level")
	GateSim.feed(st, g, 0.5)
	assert_eq(st.gates.level[g], 1)
	assert_eq(w.gate_value[0], 0.0)
	assert_almost_eq(w.gate_progress[0], 1.0 / 3.0, 1e-5)
	var grew := SimTestKit.drain(w)
	assert_eq(grew.count_of(SimEventBuffer.Kind.GATE_GREW), 1)
	var k := grew.count - 1
	assert_eq([grew.value[k], grew.ival[k]], [0.0, COUNT])
	assert_almost_eq(grew.z[k], -4.0, 1e-5)
	GateSim.feed(st, g, 65.0)
	assert_eq(st.gates.level[g], 3, "a big volley may raise several levels")
	assert_eq(st.gates.damage[g], 0.0, "nothing is kept at the top")


func test_one_feed_that_raises_several_levels_pushes_one_event_with_the_new_value() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -5.0, 1.0, 20, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	GateSim.feed(st, g, 3.5 * LEVEL_HP)
	assert_eq(st.gates.level[g], 3)
	assert_almost_eq(st.gates.damage[g], 0.5 * LEVEL_HP, 1e-4, "the remainder is kept")
	var grew := SimTestKit.drain(w)
	assert_eq(grew.count_of(SimEventBuffer.Kind.GATE_GREW), 1)
	assert_eq(grew.value[grew.count - 1], -2.0, "the value after the last level, -5 + 3")


func test_a_hit_below_level_hp_adds_up_with_the_next_one() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -5.0, 1.0, 20, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	for k in 5:
		GateSim.feed(st, g, 10.0)
	assert_eq(st.gates.level[g], 1, "50 damage at 30 per level")
	assert_almost_eq(st.gates.damage[g], 20.0, 1e-4)


func test_one_base_hit_raises_a_small_armys_gate_by_exactly_one_step() -> void:
	# level_hp = hp_per_level (10) for an army weaker than reference_power, and a rifle bullet
	# deals 10: one hit, one step.
	var w := _arena(-8.0)
	var st := SimTestKit.state(w)
	var g := SimTestKit.put_growth_gate(w, COUNT, -5.0, 1.0, 100, 10.0, -4.0)
	assert_eq(w.gate_value[0], -5.0)
	GateSim.feed(st, g, 10.0)
	assert_eq(w.gate_value[0], -4.0)
	GateSim.feed(st, g, 10.0)
	assert_eq(w.gate_value[0], -3.0)


func test_a_negative_count_ladder_steps_by_one_per_hit_and_crosses_zero() -> void:
	var w := _arena(-8.0)
	var st := SimTestKit.state(w)
	var g := SimTestKit.put_growth_gate(w, COUNT, -3.0, 1.0, 7, 10.0, -4.0)
	var seen := PackedFloat32Array()
	for k in 6:
		GateSim.feed(st, g, 10.0)
		seen.append(w.gate_value[0])
	assert_eq(seen, PackedFloat32Array([-2.0, -1.0, 0.0, 1.0, 2.0, 3.0]))
	assert_false(st.gates.can_grow(g), "+3 is the top")


func test_a_gate_at_its_top_level_lets_bullets_through() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 3, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	GateSim.feed(st, g, 2.0 * LEVEL_HP)
	assert_eq(st.gates.level[g], 2)
	assert_eq(w.gate_progress[0], 1.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(_enemy_hp(w), 1000000.0, "bullets reach the enemy")
	assert_eq(st.gates.level[g], 2)


func test_the_gate_stops_eating_part_way_through_a_step() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -2.0, 4.0, 2, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	GateSim.feed(st, g, LEVEL_HP - 5.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(st.gates.level[g], 1)
	assert_lt(_enemy_hp(w), 1000000.0, "later bullets went on to the enemy")


func test_an_enemy_in_front_of_the_gate_takes_the_bullets() -> void:
	var w := _arena(-5.0)
	var g := SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 3, LEVEL_HP, -8.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(_enemy_hp(w), 1000000.0)
	assert_eq(SimTestKit.state(w).gates.damage[g], 0.0)
	assert_eq(SimTestKit.state(w).gates.level[g], 0)


func test_a_gate_in_front_of_the_enemy_shields_it() -> void:
	# Same gate, enemy behind it instead.
	var w := _arena(-8.0)
	SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 3, LEVEL_HP, -4.0)
	SimTestKit.run(w, SimTestKit.seconds(0.5))
	assert_eq(_enemy_hp(w), 1000000.0)


func test_plain_gates_never_block_bullets() -> void:
	var w := _arena(-8.0)
	var g := SimTestKit.put_gate(w, COUNT, 3.0, -4.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(_enemy_hp(w), 1000000.0)
	assert_eq(SimTestKit.state(w).gates.damage[g], 0.0)


func test_a_bullet_beside_the_gate_is_not_eaten() -> void:
	var w := _arena(-8.0)
	SimTestKit.put_growth_gate(w, COUNT, -2.0, 2.0, 3, LEVEL_HP, -4.0, Vector2(2.0, 4.5))
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(_enemy_hp(w), 1000000.0, "the squad is at x 0, the gate spans 2 to 4.5")


func test_a_negative_growth_gate_shot_up_gives_the_army_its_full_value() -> void:
	# ROADMAP P2-3: a -3 gate shot up to +3 and passed gives +3. 10 soldiers become 13.
	var shot_up := _arena(-8.0, {})
	var st := SimTestKit.state(shot_up)
	ArmyOps.add_soldiers(st, 0, 9)
	var g := SimTestKit.put_growth_gate(shot_up, COUNT, -3.0, 1.0, 7, 10.0, -4.0)
	var steps := SimTestKit.run_until(
		shot_up, func(w: SimWorld) -> bool: return w.gate_level[0] == 6, 3000
	)
	assert_gt(steps, 0, "the squad shot the gate to its top level")
	assert_eq(shot_up.gate_value[0], 3.0)
	st.gates.z[g] = -0.01
	st.battle.scroll_speed = 6.0
	var before := shot_up.soldier_total
	shot_up.step(SimTestKit.input())
	assert_eq(shot_up.gate_count, 0)
	assert_eq(shot_up.soldier_total, before + 3)
	# The same gate passed untouched costs three soldiers. Damage 0, because the squad fires in the
	# same step it reaches the gate (D19) and would otherwise raise it.
	var untouched := SimTestKit.world({"units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 1, 9)
	SimTestKit.put_growth_gate(untouched, COUNT, -3.0, 1.0, 7, 10.0, 0.0)
	untouched.step(SimTestKit.input())
	assert_eq(untouched.soldier_total, 7)


## A bullet whose single step crosses both the gate's band and an enemy: the one with the larger
## z is met first. Bullet speed 30 m/s, so it covers 0.5 m in the step.
func _cross_both(gate_z: float, bullet_z: float) -> SimWorld:
	var w := _arena(-5.0)
	SimTestKit.put_growth_gate(w, COUNT, -2.0, 4.0, 2, LEVEL_HP, gate_z)
	var st := SimTestKit.state(w)
	var shot := st.projectiles.add(0, 0.0, bullet_z, 30.0, 0.1, 10.0, 10.0)
	assert_gte(shot, 0)
	w.step(SimTestKit.input())
	return w


func test_in_one_step_the_enemy_is_met_before_a_gate_behind_it() -> void:
	var w := _cross_both(-5.2, -4.5)
	assert_eq(SimTestKit.state(w).gates.damage[0], 0.0)
	assert_lt(_enemy_hp(w), 1000000.0)


func test_in_one_step_the_gate_is_met_before_an_enemy_behind_it() -> void:
	var w := _cross_both(-4.4, -4.2)
	assert_eq(SimTestKit.state(w).gates.damage[0], 10.0)
	assert_eq(_enemy_hp(w), 1000000.0)


func test_a_fast_bullet_cannot_skip_over_the_gate() -> void:
	var w := _arena(-8.0)
	SimTestKit.put_growth_gate(w, COUNT, -2.0, 4.0, 2, LEVEL_HP, -4.0)
	var st := SimTestKit.state(w)
	# 90 m/s is 1.5 m a step, more than the 0.6 m gate band.
	st.projectiles.add(0, 0.0, -2.9, 90.0, 0.1, 10.0, 10.0)
	SimTestKit.run(w, 2)
	assert_eq(st.gates.damage[0], 10.0)
