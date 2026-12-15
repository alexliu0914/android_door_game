extends GutTest
## Team bonuses (GAME_DESIGN 4.4, GAME_BALANCE 5.4): additive, capped by gates.json, applied by
## WeaponSim, and counted in the HUD power. Test rifle: 10 damage, 2 shots/s, range 10 m.

const RIFLE := 0
const GUARD := 1
const ATK := GateEffect.Kind.ATK
const SPD := GateEffect.Kind.SPD
const RANGE := GateEffect.Kind.RANGE

# A stationary, sturdy dummy that is 9 m away (or 12 m with spawn_z -12), harmless to the squad.
const DUMMY := {
	"enemies.enemies.0.speed": 0.0,
	"enemies.enemies.0.hp": 100000.0,
	"enemies.enemies.0.melee_dps": 0.0,
	"battle.arena.spawn_z": -9.0,
}


func _bonus(w: SimWorld, kind: GateEffect.Kind, amount: float) -> void:
	ArmyOps.add_bonus(SimTestKit.state(w), kind, amount)


func _shots_in(overrides: Dictionary, kind: GateEffect.Kind, amount: float, seconds: float) -> int:
	var w := SimTestKit.world(overrides)
	_bonus(w, kind, amount)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(seconds))
	return w.shots_fired


func test_bonuses_add_up_instead_of_compounding() -> void:
	var w := SimTestKit.world()
	_bonus(w, ATK, 0.5)
	_bonus(w, ATK, 0.5)
	_bonus(w, SPD, 0.25)
	_bonus(w, RANGE, 0.1)
	assert_almost_eq(w.atk_bonus, 1.0, 0.0001, "+50% and +50% is +100%, not x2.25")
	assert_almost_eq(w.spd_bonus, 0.25, 0.0001)
	assert_almost_eq(w.range_bonus, 0.1, 0.0001)


func test_bonuses_stop_at_their_caps() -> void:
	var w := SimTestKit.world()
	for kind in [ATK, SPD, RANGE]:
		_bonus(w, kind, 3.0)
		_bonus(w, kind, 3.0)
	assert_eq([w.atk_bonus, w.spd_bonus, w.range_bonus], [4.0, 2.0, 0.5])


func test_a_negative_amount_cannot_push_a_bonus_below_zero() -> void:
	var w := SimTestKit.world()
	_bonus(w, ATK, 0.3)
	_bonus(w, ATK, -1.0)
	assert_eq(w.atk_bonus, 0.0)


func test_atk_scales_the_damage_of_every_shot() -> void:
	var damage := []
	for atk in [0.0, 1.5]:
		var w := SimTestKit.world(DUMMY)
		_bonus(w, ATK, atk)
		w.step(SimTestKit.input(0.0, 1))
		SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.enemy_hp[0] < 100000.0)
		damage.append(100000.0 - w.enemy_hp[0])
	assert_eq(damage, [10.0, 25.0])


func test_spd_shortens_the_time_between_shots() -> void:
	# 2 shots/s: the first at once, then one every 0.5 s. With +100% every 0.25 s.
	var slow := _shots_in(DUMMY, ATK, 0.0, 3.0)
	var fast := _shots_in(DUMMY, SPD, 1.0, 3.0)
	assert_between(slow, 6, 8)
	assert_between(fast, 12, 14)


func test_range_lets_soldiers_shoot_further() -> void:
	# Soldiers fire with or without a target (D19), so range shows in what the bullets reach.
	var far := DUMMY.duplicate()
	far["battle.arena.spawn_z"] = -12.0
	assert_eq(_damage_in(far, 0.0, 2.0), 0.0, "12 m is beyond the 10 m range")
	assert_eq(_damage_in(far, 0.1, 2.0), 0.0, "+10% is 11 m, still short")
	assert_gt(_damage_in(far, 0.5, 2.0), 0.0, "+50% is 15 m")


func _damage_in(overrides: Dictionary, range_bonus: float, seconds: float) -> float:
	var w := SimTestKit.world(overrides)
	_bonus(w, RANGE, range_bonus)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(seconds))
	return 100000.0 - w.enemy_hp[0]


func test_range_also_carries_the_bullet_that_far() -> void:
	var far := DUMMY.duplicate()
	far["battle.arena.spawn_z"] = -14.0
	var w := SimTestKit.world(far)
	_bonus(w, RANGE, 0.5)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	assert_lt(w.enemy_hp[0], 100000.0, "bullets travel the extended range")


func test_power_is_field_dps_times_atk_and_spd() -> void:
	# rifle 10 x 1 x 2 = 20, guard 5 x 1 x 1 = 5.
	var s := SimState.new(RunConfig.new(1), SimTestKit.registry())
	ArmyOps.add_soldiers(s, RIFLE, 3)
	ArmyOps.add_soldiers(s, GUARD, 1)
	assert_almost_eq(ArmyOps.power(s), 65.0, 0.001)
	ArmyOps.add_bonus(s, ATK, 0.5)
	ArmyOps.add_bonus(s, SPD, 0.2)
	ArmyOps.add_bonus(s, RANGE, 0.5)
	assert_almost_eq(ArmyOps.power(s), 65.0 * 1.5 * 1.2, 0.001, "range does not count")


func test_power_ignores_the_reserve() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 309)
	assert_eq(w.reserve_count, 10)
	assert_almost_eq(w.power, 300.0 * 20.0, 0.01)
