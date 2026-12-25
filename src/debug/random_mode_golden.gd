class_name RandomModeGolden
extends RefCounted
## Fingerprint of the random mode as it plays today (D36): the opening of many seeds and a few whole
## bot games. Hand-made levels (P4-C) will share the battle systems, and nothing they add may change
## one step of it. tools/update_golden.sh leaves the file alone unless --random-mode is given, which
## takes a decision to change the random mode itself.

const PATH := "res://tests/golden/random_mode.json"
const LEVEL := "level_1"
## Every seed's schedule, and the first rows of barrels and gates: the first row of gates enters
## within this many steps.
const OPENING_SEEDS := 40
const OPENING_STEPS := 240
const GAMES: Array[Array] = [
	["greedy", 101], ["mediocre", 101], ["greedy", 168410597], ["mediocre", 168410597]
]
const LIMIT_SECONDS := 120.0


## What decides when a barrel or gate row has to wait for room, which no recorded game happens to
## reach: 32 barrels are on the road in hardly any run, but they can be.
static func limits(registry: DataRegistry) -> Dictionary:
	return {
		"barrels": CrateStore.CAPACITY,
		"gates": GateStore.CAPACITY,
		"spikes": HazardStore.CAPACITY,
		"enemies": EnemyStore.CAPACITY,
		"spawn_z": registry.battle.spawn_z,
		"despawn_z": registry.battle.despawn_z,
	}


static func run_all(registry: DataRegistry) -> Dictionary:
	var openings := {}
	for run_seed in range(1, OPENING_SEEDS + 1):
		openings[str(run_seed)] = opening(registry, run_seed)
	var games := {}
	for game: Array in GAMES:
		games["%s %d" % game] = play(registry, game[0], game[1])
	return {"limits": limits(registry), "openings": openings, "games": games}


## State of a run nobody steers after OPENING_STEPS, and its whole schedule.
static func opening(registry: DataRegistry, run_seed: int) -> String:
	var world := _world(registry, run_seed)
	var input := SimInput.new()
	for k in OPENING_STEPS:
		world.step(input)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(world.schedule_times.to_byte_array())
	context.update(world.schedule_kinds.to_byte_array())
	return "%x %s" % [world.state_hash(), context.finish().hex_encode().left(16)]


static func play(registry: DataRegistry, bot_name: String, run_seed: int) -> Dictionary:
	var world := _world(registry, run_seed)
	var bot := BotRunner.make_bot(bot_name, registry, run_seed)
	var input := SimInput.new()
	while world.phase in [SimWorld.Phase.RUNNING, SimWorld.Phase.BOSS]:
		if world.step_index >= LIMIT_SECONDS / SimWorld.DT:
			break
		bot.decide(world, input)
		world.step(input)
	return {
		"hash": "%x" % world.state_hash(),
		"steps": world.step_index,
		"won": world.phase == SimWorld.Phase.WON,
		"peak": world.peak_soldiers,
		"tier": world.weapon_tier,
	}


static func load_golden() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


static func _world(registry: DataRegistry, run_seed: int) -> SimWorld:
	var config := RunConfig.new(run_seed, RunConfig.Mode.BATTLE, 0, LEVEL)
	return SimWorld.new(config, registry)
