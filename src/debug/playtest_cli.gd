extends SceneTree
## Headless entry point for tools/playtest.sh (TEST_PLAN.md section 4): plays a level with bots
## and prints one JSON line per run, "playtest: {...}". The shell script splits seeds across
## processes and summarises.
##
## Usage: godot --headless --script res://src/debug/playtest_cli.gd -- --level=level_1
##        [--seeds=10] [--first-seed=1] [--bots=greedy,mediocre] [--max-seconds=600]
##        (a bot name ending in -nododge never dodges warned boss attacks, BotRunner.NO_DODGE)
##        [--data=<dir>]   a copy of data/ to try balance changes on (schemas stay data/schema)


func _initialize() -> void:
	var options := {
		"level": "",
		"seeds": "10",
		"first-seed": "1",
		"bots": "greedy,mediocre",
		"max-seconds": "600",
		"data": DataRegistry.DATA_DIR,
	}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2 or not options.has(parts[0]):
			printerr("playtest_cli.gd: unknown argument %s" % arg)
			quit(2)
			return
		options[parts[0]] = parts[1]
	var registry := DataRegistry.load_dir(options["data"])
	if not registry.is_valid():
		for error in registry.errors:
			printerr(error)
		quit(1)
		return
	if registry.level_index(options["level"]) < 0:
		printerr("playtest_cli.gd: no level '%s' in levels.json" % options["level"])
		quit(2)
		return
	quit(_run(registry, options))


func _run(registry: DataRegistry, options: Dictionary) -> int:
	var first := int(options["first-seed"])
	var seeds := int(options["seeds"])
	for bot: String in (options["bots"] as String).split(","):
		if not BotRunner.is_bot(bot):
			printerr("playtest_cli.gd: unknown bot %s" % bot)
			return 2
		for k in seeds:
			var result := BotRunner.play(
				bot, options["level"], first + k, registry, float(options["max-seconds"])
			)
			result["level"] = registry.levels[registry.level_index(options["level"])].id
			print("playtest: " + JSON.stringify(result))
	return 0
