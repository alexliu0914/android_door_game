extends GutTest
## Spike traps (P3-16, D22, ARCHITECTURE.md 4.11): placed by the level's schedule, they scroll
## with the world; while their spikes are out, soldiers touching them fall. Some are always out,
## others cycle. They do not stop bullets. Test data: 2 m wide, 1 m deep, always out unless a test
## says otherwise; a cycle is 2 s, out for the first half.

const LEVEL := "levels.levels.0."


func _world(overrides: Dictionary = {}, soldiers: int = 1) -> SimWorld:
	return SimTestKit.world(overrides, RunConfig.Mode.BATTLE, 1, soldiers - 1)


## A spike trap from x0 to x1 at z; period 0 means always out.
func _put(
	w: SimWorld, x0: float, x1: float, z: float, period: float = 0.0, phase: float = 0.0
) -> int:
	return SimTestKit.state(w).hazards.add(x0, x1, z, period, phase)


func test_spikes_arrive_on_the_level_schedule() -> void:
	var w := _world(
		{LEVEL + "spikes.count": 2, LEVEL + "spikes.first_at": 1.0, LEVEL + "spikes.interval": 2.0}
	)
	SimTestKit.run(w, SimTestKit.seconds(0.95))
	assert_eq(w.hazards.count, 0)
	SimTestKit.run(w, SimTestKit.seconds(0.1))
	assert_eq(w.hazards.count, 1)
	assert_almost_eq(w.hazards.z[0], -30.0, 1e-4, "at battle.spawn_z")
	assert_almost_eq(w.hazards.x_max[0] - w.hazards.x_min[0], 2.0, 1e-4)
	assert_gte(w.hazards.x_min[0], -4.5)
	assert_lte(w.hazards.x_max[0], 4.5)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.hazards.count, 2)


func test_soldiers_on_out_spikes_fall() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0, "units.units.0.damage": 0})
	_put(w, -1.0, 1.0, -2.0)
	SimTestKit.run(w, SimTestKit.seconds(2.0))
	assert_eq(w.soldier_total, 0)
	assert_gt(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.SPIKE_HIT), 0)


func test_spikes_beside_the_squad_hurt_nobody() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0})
	_put(w, 1.0, 3.0, -2.0)
	SimTestKit.run(w, SimTestKit.seconds(3.0))
	assert_eq(w.soldier_total, 1)


func test_invincible_soldiers_cross_spikes() -> void:
	var w := _world({"battle.arena.scroll_speed": 3.0})
	_put(w, -1.0, 1.0, -2.0)
	SimTestKit.run(w, SimTestKit.seconds(3.0), SimTestKit.input(0.0, 0, true))
	assert_eq(w.soldier_total, 1)


func test_cycling_spikes_only_hurt_while_out() -> void:
	# Stationary on the squad: out for 1 s, in for 1 s. Phase 1 s starts it retracted.
	var w := _world()
	var i := _put(w, -1.0, 1.0, 0.0, 2.0, 1.0)
	assert_false(w.hazards.active[i])
	SimTestKit.run(w, SimTestKit.seconds(0.9))
	assert_eq(w.soldier_total, 1, "retracted")
	SimTestKit.run(w, SimTestKit.seconds(0.2))
	assert_eq(w.soldier_total, 0, "out again after a second")


func test_spikes_do_not_stop_bullets() -> void:
	var w := _world({"enemies.enemies.0.speed": 0.0, "battle.arena.spawn_z": -8.0})
	w.step(SimTestKit.input(0.0, 1))
	_put(w, -1.0, 1.0, -4.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_lt(w.enemy_hp[0], 30.0)


func test_spikes_leave_past_the_despawn_line_and_for_the_boss() -> void:
	var w := _world({"battle.arena.scroll_speed": 10.0})
	_put(w, 2.0, 4.0, 25.0)
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.hazards.count, 0, "past despawn_z")
	_put(w, 2.0, 4.0, -10.0)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	assert_eq(w.hazards.count, 0, "the boss clears the lane")
