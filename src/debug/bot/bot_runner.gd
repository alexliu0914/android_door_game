class_name BotRunner
extends RefCounted
## Plays one whole level with a bot, headless (TEST_PLAN.md section 4), and reports what a
## playtest summary needs.

const BOTS: PackedStringArray = ["greedy", "mediocre"]


static func make_bot(name: String, registry: DataRegistry, run_seed: int) -> Bot:
	match name:
		"greedy":
			return GreedyBot.new(registry)
		"mediocre":
			return MediocreBot.new(registry, run_seed)
	push_error("unknown bot %s" % name)
	return null


## Runs until the run ends or max_seconds pass. The result holds: bot, seed, won, ended (false
## when max_seconds ran out), seconds, kills, peak soldiers, and the power and soldiers the army
## had when the boss arrived (-1 if it never did).
static func play(
	bot_name: String, level_id: String, run_seed: int, registry: DataRegistry, max_seconds: float
) -> Dictionary:
	var world := SimWorld.new(RunConfig.new(run_seed, RunConfig.Mode.BATTLE, 0, level_id), registry)
	var bot := make_bot(bot_name, registry, run_seed)
	var input := SimInput.new()
	var events := SimEventBuffer.new()
	var boss_power := -1.0
	var boss_soldiers := -1
	var limit := roundi(max_seconds / SimWorld.DT)
	while world.step_index < limit and _running(world):
		bot.decide(world, input)
		world.step(input)
		events = world.drain_events(events)
		if boss_power < 0.0 and world.level.boss_started:
			boss_power = world.power
			boss_soldiers = world.soldier_total
	return {
		"bot": bot_name,
		"seed": run_seed,
		"won": world.phase == SimWorld.Phase.WON,
		"ended": not _running(world),
		"seconds": snappedf(world.step_index * SimWorld.DT, 0.01),
		"kills": world.kills,
		"peak_soldiers": world.peak_soldiers,
		"boss_power": roundi(boss_power),
		"boss_soldiers": boss_soldiers,
		"boss_hp_left": roundf(world.boss.hp) if world.level.boss_started else -1.0,
	}


static func _running(world: SimWorld) -> bool:
	return world.phase == SimWorld.Phase.RUNNING or world.phase == SimWorld.Phase.BOSS
