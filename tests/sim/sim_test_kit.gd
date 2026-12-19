class_name SimTestKit
extends RefCounted
## Builds small worlds from test-only definitions (TEST_PLAN.md 3.1), so balancing data/*.json
## never breaks a rule test. The spawner is off by default; tests spawn enemies on purpose with
## SimInput.spawn_enemies, and aim_spread 0 puts them exactly in front of the squad centre.

const DT := 1.0 / 60.0
const TEST_DATA_DIR := "res://tests/sim/fixtures/test_data"


## The test definitions in tests/sim/fixtures/test_data/, parsed fresh on every call so tests
## can change them freely.
static func docs() -> Dictionary:
	var d := {}
	for file in DataRegistry.FILES:
		var path := "%s/%s.json" % [TEST_DATA_DIR, file]
		d[file] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d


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


## Overrides giving the test boss the P4-A approach, strafe and jump (the values of data/ at the
## time), for tests of those behaviours.
static func boss_moves() -> Dictionary:
	return {
		"bosses.bosses.0.motion":
		{
			"near_gap": 2.0,
			"step_min": 1.5,
			"step_max": 3.0,
			"retreat_min": 3.0,
			"retreat_max": 5.0,
			"strafe_min_move": 1.5,
			"strafe_accel": 4.0,
			"hold_min": 0.3,
			"hold_max": 0.9,
			"phases":
			[
				{"approach_speed": 1.5, "strafe_speed": 2.0},
				{"approach_speed": 2.0, "strafe_speed": 3.0},
			],
		},
		"bosses.bosses.0.jump":
		{
			"reach": 0.5,
			"phases":
			[
				{"telegraph": 1.3, "radius": 1.8, "hit_ratio": 0.2, "airtime": 0.6, "recover": 0.6},
				{
					"telegraph": 1.0,
					"radius": 2.0,
					"hit_ratio": 0.25,
					"airtime": 0.5,
					"recover": 0.45
				},
			],
		},
	}


## The jump of boss_moves() as the boss's own "jump" field, for tests that edit the documents.
static func boss_moves_doc() -> Dictionary:
	return {"jump": boss_moves()["bosses.bosses.0.jump"]}


static func world(
	overrides: Dictionary = {},
	mode: int = RunConfig.Mode.BATTLE,
	run_seed: int = 1,
	extra_soldiers: int = 0
) -> SimWorld:
	return SimWorld.new(RunConfig.new(run_seed, mode, extra_soldiers), registry(overrides))


static func input(
	lateral: float = 0.0, spawn: int = 0, invincible: bool = false, gate_row: bool = false
) -> SimInput:
	var i := SimInput.new()
	i.spawn_gate_row = gate_row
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


## The world's private state, for tests that set up situations the public API cannot reach.
static func state(w: SimWorld) -> SimState:
	return w._state


static func drain(w: SimWorld) -> SimEventBuffer:
	return w.drain_events(SimEventBuffer.new())


## Puts a plain gate (one level, `value`) straight into the store (rows are what the generator
## makes; rule tests want exact gates). Returns its index.
static func put_gate(
	w: SimWorld,
	kind: GateEffect.Kind,
	value: float,
	z: float = 0.0,
	x_range: Vector2 = Vector2(-4.5, 4.5),
	row: int = 0,
	unit: int = -1
) -> int:
	var i := state(w).gates.add(row, kind, x_range.x, x_range.y, z, value)
	state(w).gates.unit[i] = unit
	return i


## Puts a growth gate whose value is base + level x step for `levels` levels, each level taking
## level_hp of bullet damage. Returns its index.
static func put_growth_gate(
	w: SimWorld,
	kind: GateEffect.Kind,
	base: float,
	step: float,
	levels: int,
	level_hp: float,
	z: float = 0.0,
	x_range: Vector2 = Vector2(-4.5, 4.5),
	row: int = 0
) -> int:
	return state(w).gates.add(row, kind, x_range.x, x_range.y, z, base, step, levels, level_hp)


## Every value of gate i's ladder, lowest first.
static func ladder_of(g: GateStore, i: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in g.levels[i]:
		out.append(g.base[i] + k * g.step[i])
	return out
