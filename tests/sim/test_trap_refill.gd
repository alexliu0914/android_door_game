extends GutTest
## A barrel or spikes take one soldier from each place they cross (ARCHITECTURE.md 4.11): the
## reserve refills the place at once, and the newcomer, standing on the same obstacle, must not fall
## to it too, or one obstacle would drain the whole reserve through a single place. Test data: one
## soldier on the field, five in the reserve, bullets that do no damage.


func _world(overrides: Dictionary = {}) -> SimWorld:
	overrides["units.units.0.damage"] = 0
	var w := SimTestKit.world(overrides)
	SimTestKit.state(w).reserve_by_type[0] = 5
	return w


func test_spikes_take_one_soldier_from_the_place_they_cross() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0})
	SimTestKit.state(w).hazards.add(-1.0, 1.0, -2.0, 0.0, 0.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.soldier_total, 5, "one of six fell")


func test_a_barrel_takes_one_soldier_from_the_place_it_crosses() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0})
	SimTestKit.state(w).crates.add(0.0, 0.5, -2.0, 1000.0, CrateReward.Kind.NONE, 0.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.soldier_total, 5, "one of six fell")


func test_spikes_that_come_out_again_take_another_soldier() -> void:
	# Stationary on the squad: out for the 1st second, in for the 2nd, out again for the 3rd.
	var w := _world()
	SimTestKit.state(w).hazards.add(-1.0, 1.0, 0.0, 2.0, 0.0)
	SimTestKit.run(w, SimTestKit.seconds(1.5))
	assert_eq(w.soldier_total, 5, "one fell while they were out")
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.soldier_total, 4, "and one more the second time")


func test_a_soldier_killed_by_something_else_does_not_shield_its_place() -> void:
	# Dead before the spikes reached it: they have taken nobody from this place yet.
	var w := _world()
	var st := SimTestKit.state(w)
	st.soldiers.hp[0] = 0.0
	st.hazards.add(-1.0, 1.0, 0.0, 0.0, 0.0)
	SimTestKit.run(w, 2)
	assert_eq(w.soldier_total, 4, "the soldier that was dead, then its replacement")
