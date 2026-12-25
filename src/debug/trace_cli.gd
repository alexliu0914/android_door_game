extends SceneTree
## Headless entry point for tools/compare_sim.sh: plays bot runs and writes the simulation's
## fingerprint after every step, so two versions of the game can be compared step by step.
##
## The script copies this file into a checkout of an older version and runs it there too, so it
## may only use what v0.1.7 (commit 100bdc2) already has.
##
## Usage: godot --headless --script res://src/debug/trace_cli.gd -- --out=<file> --seeds=1,2
##        [--bots=greedy,mediocre] [--level=level_1] [--max-seconds=600]
## Seeds are any uint32; a bot name may end in -nododge (BotRunner.NO_DODGE).
##
## The file holds, per run, a line "run <bot> <seed>" and then one line per step from 0 (before
## the first): "<step> <SimWorld.state_hash() in hex> <digest of the step's events>". Standard
## output gets one JSON line per run, "trace: {...}".

const MAX_SEED := 0xFFFFFFFF
const LANDED: Array[SimEventBuffer.Kind] = [
	SimEventBuffer.Kind.BOSS_CHARGE_HIT,
	SimEventBuffer.Kind.BOSS_JUMP_LANDED,
	SimEventBuffer.Kind.BOSS_SMASH_LANDED,
]


func _initialize() -> void:
	var options := {
		"out": "",
		"seeds": "",
		"bots": "greedy,mediocre",
		"level": "level_1",
		"max-seconds": "600",
	}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2 or not options.has(parts[0]):
			_fail("unknown argument %s" % arg)
			return
		options[parts[0]] = parts[1]
	var registry := DataRegistry.load_dir()
	if not registry.is_valid():
		_fail("\n".join(registry.errors))
		return
	var problem := _problem(options, registry)
	if problem != "":
		_fail(problem)
		return
	var out := FileAccess.open(options["out"], FileAccess.WRITE)
	if out == null:
		_fail("cannot write '%s'" % options["out"])
		return
	var level: String = options["level"]
	var max_seconds := float(options["max-seconds"])
	for bot: String in (options["bots"] as String).split(","):
		for run_seed: String in (options["seeds"] as String).split(","):
			var summary := trace(bot, int(run_seed), level, registry, max_seconds, out)
			print("trace: " + JSON.stringify(summary))
	out.close()
	quit(0)


func _fail(message: String) -> void:
	printerr("trace_cli.gd: " + message)
	quit(2)


static func _problem(options: Dictionary, registry: DataRegistry) -> String:
	for run_seed: String in (options["seeds"] as String).split(","):
		if not run_seed.is_valid_int() or int(run_seed) < 0 or int(run_seed) > MAX_SEED:
			return "'%s' is not a uint32 seed" % run_seed
	for bot: String in (options["bots"] as String).split(","):
		if not BotRunner.is_bot(bot):
			return "unknown bot '%s'" % bot
	if registry.level_index(options["level"]) < 0:
		return "no level '%s' in levels.json" % options["level"]
	return "" if float(options["max-seconds"]) > 0.0 else "--max-seconds must be above 0"


## Plays one run as BotRunner.play does, writes its lines to out and returns its summary.
static func trace(
	bot_name: String,
	run_seed: int,
	level_id: String,
	registry: DataRegistry,
	max_seconds: float,
	out: FileAccess
) -> Dictionary:
	var world := SimWorld.new(RunConfig.new(run_seed, RunConfig.Mode.BATTLE, 0, level_id), registry)
	var bot := BotRunner.make_bot(bot_name, registry, run_seed)
	var input := SimInput.new()
	var events := SimEventBuffer.new()
	var limit := roundi(max_seconds / SimWorld.DT)
	var all_steps := HashingContext.new()
	all_steps.start(HashingContext.HASH_SHA256)
	var tally := PackedInt32Array()
	tally.resize(SimEventBuffer.Kind.size())
	var arrival := {}
	var hurt := 0
	out.store_line("run %s %d" % [bot_name, run_seed])
	_store_step(world, events, out, all_steps)
	while world.step_index < limit and _running(world):
		bot.decide(world, input)
		world.step(input)
		events = world.drain_events(events)
		_store_step(world, events, out, all_steps)
		for e in events.count:
			tally[events.kind[e]] += 1
			hurt += 1 if events.kind[e] in LANDED and events.value[e] > 0.0 else 0
		if arrival.is_empty() and world.level.boss_started:
			arrival = _arrival(world)
	var summary := {"seed": run_seed, "bot": bot_name}
	summary.merge(_result(world, arrival, tally))
	summary["boss_attacks_hurt"] = hurt
	summary["digest"] = _hex(all_steps.finish())
	return summary


static func _store_step(
	world: SimWorld, events: SimEventBuffer, out: FileAccess, all_steps: HashingContext
) -> void:
	var line := "%d %016x %s" % [world.step_index, world.state_hash(), event_digest(events)]
	out.store_line(line)
	all_steps.update((line + "\n").to_utf8_buffer())


## Covers every field of every event in the order they were pushed, bit for bit, and how many did
## not fit. Whole arrays at once, because a step can hold hundreds of events.
static func event_digest(events: SimEventBuffer) -> String:
	var n := events.count
	var bytes := PackedInt32Array([n, events.dropped]).to_byte_array()
	bytes.append_array(events.kind.slice(0, n).to_byte_array())
	bytes.append_array(events.x.slice(0, n).to_byte_array())
	bytes.append_array(events.z.slice(0, n).to_byte_array())
	bytes.append_array(events.value.slice(0, n).to_byte_array())
	bytes.append_array(events.ival.slice(0, n).to_byte_array())
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return _hex(ctx.finish())


static func _hex(sha: PackedByteArray) -> String:
	return sha.hex_encode().left(16)


## The army and the clock when the boss arrived.
static func _arrival(world: SimWorld) -> Dictionary:
	return {
		"boss_at": snappedf(world.step_index * SimWorld.DT, 0.01),
		"boss_field": world.soldier_count,
		"boss_reserve": world.reserve_count,
		"boss_soldiers": world.soldier_total,
		"boss_tier": world.weapon_tier,
	}


## Arrival figures are -1 when the boss never came. An attack that landed may have hit nobody.
static func _result(world: SimWorld, arrival: Dictionary, tally: PackedInt32Array) -> Dictionary:
	var result := {
		"won": world.phase == SimWorld.Phase.WON,
		"ended": not _running(world),
		"seconds": snappedf(world.step_index * SimWorld.DT, 0.01),
	}
	for key: String in ["boss_at", "boss_field", "boss_reserve", "boss_soldiers", "boss_tier"]:
		result[key] = arrival.get(key, -1)
	var landed := 0
	for kind in LANDED:
		landed += tally[kind]
	result["end_field"] = world.soldier_count
	result["end_reserve"] = world.reserve_count
	result["end_tier"] = world.weapon_tier
	result["boss_attacks_started"] = world.boss.attacks
	result["boss_attacks_landed"] = landed
	result["casualties"] = tally[SimEventBuffer.Kind.SOLDIER_KILLED]
	result["rescues"] = tally[SimEventBuffer.Kind.BOSS_RESCUE]
	result["steps"] = world.step_index
	result["final_hash"] = "%016x" % world.state_hash()
	return result


static func _running(world: SimWorld) -> bool:
	return world.phase == SimWorld.Phase.RUNNING or world.phase == SimWorld.Phase.BOSS
