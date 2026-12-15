extends GutTest
## Which barrels carry a weapon upgrade (ARCHITECTURE.md 4.11): never more than can still raise
## the weapon, or a barrel would show an upgrade and give nothing to whoever broke it. Test data
## here: two weapon tiers, four rows of three barrels a second apart, every barrel rewarded, three
## in four of them with a weapon.

const LEVEL := "levels.levels.0."


func _world() -> SimWorld:
	return (
		SimTestKit
		. world(
			{
				"units.units.0.damage": 0,
				"obstacles.barrels.reward_chance": 1.0,
				"obstacles.barrels.rewards.weapon.weight": 3.0,
				LEVEL + "barrel_rows.count": 4,
				LEVEL + "barrel_rows.interval": 1.0,
			}
		)
	)


func _weapon_barrels(w: SimWorld) -> int:
	var n := 0
	for i in w.crates.count:
		if w.crates.reward[i] == CrateReward.Kind.WEAPON:
			n += 1
	return n


func test_no_weapon_barrel_is_made_once_the_weapon_is_at_the_top() -> void:
	var w := _world()
	SimTestKit.state(w).weapon_tier = 1
	SimTestKit.run(w, SimTestKit.seconds(3.5))
	assert_eq(w.crates.count, 12)
	assert_eq(_weapon_barrels(w), 0)


func test_weapon_barrels_on_the_lane_never_outnumber_the_tiers_left() -> void:
	var w := _world()
	SimTestKit.run(w, SimTestKit.seconds(3.5))
	assert_eq(w.crates.count, 12)
	assert_eq(_weapon_barrels(w), 1, "one tier left: a second weapon barrel could only be wasted")
