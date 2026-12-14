class_name GoldenScenarios
extends RefCounted
## Baseline scenarios for the determinism test (TEST_PLAN.md 3.3). Each one fixes a seed, a
## mode, a step count and a scripted input, and runs on the real data/*.json. A changed hash
## means behaviour changed: fix it if unintended, or run tools/update_golden.sh and say in the
## commit message which behaviour changed and why.

const GOLDEN_PATH := "res://tests/golden/p1.json"


static func names() -> PackedStringArray:
	return ["battle_weave", "battle_idle", "stress"]


static func run(scenario: String, registry: DataRegistry) -> Dictionary:
	var world: SimWorld
	var steps: int
	match scenario:
		"battle_weave":
			world = SimWorld.new(RunConfig.new(1001), registry)
			steps = 3600
		"battle_idle":
			world = SimWorld.new(RunConfig.new(2002), registry)
			steps = 3600
		"stress":
			world = SimWorld.new(RunConfig.new(3003, RunConfig.Mode.STRESS), registry)
			steps = 300
		_:
			push_error("unknown golden scenario %s" % scenario)
			return {}
	var input := SimInput.new()
	var events := SimEventBuffer.new()
	for k in steps:
		_script_input(scenario, k, input)
		world.step(input)
		events = world.drain_events(events)
	return {
		"hash": str(world.state_hash()),
		"steps": steps,
		"final_step": world.step_index,
		"phase": world.phase,
		"kills": world.kills,
		"soldiers": world.soldier_count,
	}


static func run_all(registry: DataRegistry) -> Dictionary:
	var results := {}
	for scenario in names():
		results[scenario] = run(scenario, registry)
	return results


static func load_golden() -> Dictionary:
	if not FileAccess.file_exists(GOLDEN_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN_PATH))
	return parsed["scenarios"] if parsed is Dictionary else {}


## Scripted player: weaves across the lane and uses the debug spawn once, so the input path
## for both kinds of command is covered.
static func _script_input(scenario: String, k: int, input: SimInput) -> void:
	input.lateral = 0.0
	input.spawn_enemies = 0
	if scenario == "battle_weave":
		input.lateral = 0.08 * sin(k * 0.02)
		input.spawn_enemies = 12 if k == 900 else 0
