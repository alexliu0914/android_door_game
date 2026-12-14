class_name SimTestKit
extends RefCounted
## Builds small worlds from test-only definitions (TEST_PLAN.md 3.1), so balancing data/*.json
## never breaks a rule test. The spawner is off by default; tests spawn enemies on purpose with
## SimInput.spawn_enemies, and aim_spread 0 puts them exactly in front of the squad centre.

const DT := 1.0 / 60.0


static func docs() -> Dictionary:
	return {
		"units":
		{
			"units":
			[
				{
					"id": "rifle",
					"name": "test rifle",
					"hp": 100,
					"damage": 10,
					"shots": 1,
					"fire_rate": 2.0,
					"range": 10.0,
					"power_cost": 1.0,
					"radius": 0.2,
					"projectile_speed": 20.0,
					"projectile_radius": 0.1,
				}
			]
		},
		"enemies":
		{
			"enemies":
			[
				{
					"id": "dummy",
					"name": "test dummy",
					"hp": 30,
					"speed": 2.0,
					"armor": 0,
					"melee_dps": 10,
					"coins": 1,
					"radius": 0.3,
				}
			]
		},
		"battle":
		{
			"arena":
			{
				"lane_width": 9.0,
				"scroll_speed": 0.0,
				"spawn_z": -30.0,
				"despawn_z": 30.0,
				"melee_reach": 0.15,
			},
			"squad":
			{
				"unit": "rifle",
				"start_soldiers": 1,
				"formation_columns": 16,
				"formation_spacing": 0.5,
			},
			"spawner":
			{
				"enemy": "dummy",
				"first_delay": 60.0,
				"interval": 60.0,
				"batch_size": 1,
				"batch_growth_every": 1,
				"batch_growth": 0,
				"max_batch": 1,
				"aim_spread": 0.0,
			},
			"stress":
			{
				"soldiers": 40,
				"enemies": 60,
				"projectiles": 100,
				"enemy_hp_scale": 10.0,
			},
		},
	}


## overrides maps "file.path.to.field" to a value, e.g. {"units.units.0.damage": 0}.
static func registry(overrides: Dictionary = {}) -> DataRegistry:
	var d := docs()
	for key: String in overrides:
		var parts := key.split(".")
		var node: Variant = d
		for i in parts.size() - 1:
			node = node[int(parts[i])] if node is Array else node[parts[i]]
		var last := parts[parts.size() - 1]
		if node is Array:
			node[int(last)] = overrides[key]
		else:
			node[last] = overrides[key]
	var reg := DataRegistry.from_dicts(d)
	assert(reg.is_valid(), "test data invalid: %s" % [reg.errors])
	return reg


static func world(
	overrides: Dictionary = {},
	mode: int = RunConfig.Mode.BATTLE,
	run_seed: int = 1,
	extra_soldiers: int = 0
) -> SimWorld:
	return SimWorld.new(RunConfig.new(run_seed, mode, extra_soldiers), registry(overrides))


static func input(lateral: float = 0.0, spawn: int = 0, invincible: bool = false) -> SimInput:
	var i := SimInput.new()
	i.lateral = lateral
	i.spawn_enemies = spawn
	i.invincible = invincible
	return i


static func run(w: SimWorld, steps: int, each: SimInput = null) -> void:
	var idle := SimInput.new() if each == null else each
	for k in steps:
		w.step(idle)


static func seconds(s: float) -> int:
	return roundi(s / DT)


## Runs until cond(world) holds; returns the number of steps taken, or -1 after max_steps.
static func run_until(w: SimWorld, cond: Callable, max_steps: int = 6000) -> int:
	var idle := SimInput.new()
	for k in max_steps:
		if cond.call(w):
			return k
		w.step(idle)
	return -1


static func drain(w: SimWorld) -> SimEventBuffer:
	return w.drain_events(SimEventBuffer.new())
