extends SceneTree
## How far the drawn figures stand from the soldiers they stand for (P4-A6.1): plays whole games
## with bots, 60 frames a second, and prints a Markdown table of the distance and of how long
## soldiers stay further than FAR from their figure, and what the mapping costs per frame.
##
## Usage: godot --headless --path . --script res://src/debug/army_report_cli.gd
##        [-- --seeds=106,143 --bots=greedy,greedy-nododge]

const DT := SimWorld.DT
const FAR := 1.0
const LIMIT_SECONDS := 120.0
const BINS := 1000

var _bins := PackedInt32Array()
var _worst: float = 0.0
var _stays := PackedFloat32Array()
var _far_since := {}
var _cost := PackedFloat64Array()


func _initialize() -> void:
	var seeds := "106,143,632,3107787609,3155835908"
	var bots := "greedy,mediocre,greedy-nododge"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = arg.trim_prefix("--seeds=")
		elif arg.begins_with("--bots="):
			bots = arg.trim_prefix("--bots=")
		else:
			printerr("army_report_cli.gd: unknown argument %s" % arg)
			quit(2)
			return
	print("| Bot | 局數 | 平均 m | P95 m | 最大 m | 超過 1 m：人時占比 | 每次持續 中位／P95／最長 s | 映射 中位／P95／最長 µs |")
	print("| --- | --- | --- | --- | --- | --- | --- | --- |")
	var registry := DataRegistry.load_dir()
	var rules := ArmyRules.new(registry)
	for bot in bots.split(","):
		_bins.clear()
		_bins.resize(BINS)
		_worst = 0.0
		_stays.clear()
		_cost.clear()
		for run_seed in seeds.split(","):
			_play(registry, rules, bot, int(run_seed))
		_print_row(bot, seeds.split(",").size())
	quit()


func _play(registry: DataRegistry, rules: ArmyRules, bot_name: String, run_seed: int) -> void:
	var world := SimWorld.new(RunConfig.new(run_seed, RunConfig.Mode.BATTLE, 0), registry)
	var bot := BotRunner.make_bot(bot_name, registry, run_seed)
	var army := ArmyMapper.new(rules)
	army.bind(world)
	var input := SimInput.new()
	var events := SimEventBuffer.new()
	_far_since.clear()
	while world.step_index < LIMIT_SECONDS / DT:
		if world.phase != SimWorld.Phase.RUNNING and world.phase != SimWorld.Phase.BOSS:
			break
		bot.decide(world, input)
		world.step(input)
		events = world.drain_events(events)
		var started := Time.get_ticks_usec()
		army.update(world, 1.0, DT, world.scroll_speed * DT, null)
		_cost.append(Time.get_ticks_usec() - started)
		_measure(army, world.step_index * DT)


func _measure(army: ArmyMapper, now: float) -> void:
	var all := army.errors()
	var still_far := {}
	for i in all.size():
		_worst = maxf(_worst, all[i])
		_bins[mini(floori(all[i] * 100.0), BINS - 1)] += 1
		if all[i] > FAR:
			var id := army.roster.ident[i]
			still_far[id] = _far_since.get(id, now)
	for id: int in _far_since:
		if not still_far.has(id):
			_stays.append(now - float(_far_since[id]))
	_far_since = still_far


func _print_row(bot: String, runs: int) -> void:
	var total := 0
	var sum := 0.0
	var far := 0
	for k in BINS:
		total += _bins[k]
		sum += _bins[k] * (k + 0.5) * 0.01
		far += _bins[k] if k * 0.01 >= FAR else 0
	var seen := 0
	var p95 := 0.0
	for k in BINS:
		seen += _bins[k]
		if seen >= total * 0.95:
			p95 = (k + 1) * 0.01
			break
	var stays := TimingStats.summarize(PackedFloat64Array(Array(_stays)))
	var cost := TimingStats.summarize(_cost)
	print(
		(
			"| %s | %d | %.2f | %.2f | %.2f | %.2f%% | %.2f／%.2f／%.1f | %d／%d／%d |"
			% [
				bot,
				runs,
				sum / total,
				p95,
				_worst,
				100.0 * far / total,
				stays["median"],
				stays["p95"],
				stays["max"],
				cost["median"],
				cost["p95"],
				cost["max"]
			]
		)
	)
