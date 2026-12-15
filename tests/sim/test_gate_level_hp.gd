extends GutTest
## Damage a growth gate needs per level (GAME_BALANCE.md 5.3, D20): hp_per_level, scaled up by
## the army's power at the moment the gate is made, so a big army does not max a gate instantly.

const GROWTH := {"gates.growth.chance": 1.0}


## level_hp of the first growth gate the generator makes, spawning rows until there is one.
func _growth_level_hp(w: SimWorld) -> float:
	var st := SimTestKit.state(w)
	var found := -1.0
	for r in 40:
		GateRowSim.spawn_row(st)
		for i in st.gates.count:
			if found < 0.0 and st.gates.is_growth(i):
				found = st.gates.level_hp[i]
		while st.gates.count > 0:
			st.gates.remove(st.gates.count - 1)
		if found >= 0.0:
			break
	return found


func test_a_small_armys_gate_takes_the_base_damage_per_level() -> void:
	var w := SimTestKit.world(GROWTH, RunConfig.Mode.BATTLE, 3, 0)
	assert_lt(w.power, 90.0, "below reference_power")
	assert_eq(_growth_level_hp(w), 10.0, "growth.hp_per_level")


func test_level_hp_scales_with_the_power_of_the_army_at_spawn() -> void:
	var small := SimTestKit.world(GROWTH, RunConfig.Mode.BATTLE, 3, 0)
	var big := SimTestKit.world(GROWTH, RunConfig.Mode.BATTLE, 3, 299)
	var expected := 10.0 * big.power / 90.0
	assert_almost_eq(_growth_level_hp(big), expected, expected * 1e-4)
	assert_gt(_growth_level_hp(big), 50.0 * _growth_level_hp(small), "300 soldiers, about 67x")


func test_level_hp_counts_the_bonuses_the_hud_shows() -> void:
	var w := SimTestKit.world(GROWTH, RunConfig.Mode.BATTLE, 3, 299)
	var before := _growth_level_hp(w)
	SimTestKit.state(w).atk_bonus = 1.0
	assert_almost_eq(_growth_level_hp(w), before * 2.0, before * 1e-3, "ATK +100% doubles power")


func test_a_plain_gate_has_no_level_hp() -> void:
	var w := SimTestKit.world({"gates.growth.chance": 0.0}, RunConfig.Mode.BATTLE, 3, 0)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	for i in st.gates.count:
		assert_false(st.gates.is_growth(i))
		assert_eq(st.gates.levels[i], 1)
		assert_eq(st.gates.level_hp[i], 0.0)
