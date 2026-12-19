class_name BotRunner
extends RefCounted
## Plays one whole level with a bot, headless (TEST_PLAN.md section 4), and reports what a
## playtest summary needs.

const BOTS: PackedStringArray = ["greedy", "mediocre"]
## Appended to a bot name ("greedy-nododge"): the same bot, but it never steps out of a warned
## boss attack (P4-A4 control runs on the same seeds). It still keeps clear of spike traps.
const NO_DODGE := "-nododge"
## Seconds at which the army's size and weapon tier are recorded (the D23 pacing targets).
const SNAPSHOTS: PackedInt32Array = [5, 15, 30, 60]


static func is_bot(name: String) -> bool:
	return name.trim_suffix(NO_DODGE) in BOTS


static func make_bot(name: String, registry: DataRegistry, run_seed: int) -> Bot:
	var bot: Bot = null
	match name.trim_suffix(NO_DODGE):
		"greedy":
			bot = GreedyBot.new(registry)
		"mediocre":
			bot = MediocreBot.new(registry, run_seed)
		_:
			push_error("unknown bot %s" % name)
			return null
	bot.dodges = not name.ends_with(NO_DODGE)
	return bot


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
	var arrival := {}
	var limit := roundi(max_seconds / SimWorld.DT)
	var army := {}
	var stats := BotStats.new()
	var boss_stats := BossStats.new(registry)
	var growth := GrowthStats.new(registry)
	var aim := AimStats.new(registry)
	var weapons := WeaponStats.new()
	var threat := ThreatStats.new()
	while world.step_index < limit and _running(world):
		bot.decide(world, input)
		for tracker: Variant in [stats, growth, threat]:
			tracker.before_step(world)
		world.step(input)
		events = world.drain_events(events)
		for tracker: Variant in [stats, boss_stats, growth, aim, weapons, threat]:
			tracker.after_step(world, events)
		for t in SNAPSHOTS:
			if world.step_index == roundi(t / SimWorld.DT):
				army["soldiers_%d" % t] = world.soldier_total
				army["tier_%d" % t] = world.weapon_tier
		if arrival.is_empty() and world.level.boss_started:
			arrival = _arrival(world)
	var result := {
		"bot": bot_name,
		"seed": run_seed,
		"won": world.phase == SimWorld.Phase.WON,
		"ended": not _running(world),
		"seconds": snappedf(world.step_index * SimWorld.DT, 0.01),
		"kills": world.kills,
		"peak_soldiers": world.peak_soldiers,
		"boss_at": arrival.get("boss_at", -1.0),
		"boss_hp_left": roundf(world.boss.hp) if world.level.boss_started else -1.0,
	}
	_add_army(result, arrival, army, world.weapon_tier)
	for tracker: Variant in [stats, boss_stats, threat]:
		tracker.add_to(result, world)
	for tracker: Variant in [growth, aim, weapons]:
		tracker.add_to(result)
	return result


## The army when the boss arrived (-1 if it never did) and at each snapshot.
static func _add_army(result: Dictionary, arrival: Dictionary, army: Dictionary, tier: int) -> void:
	for key in ["boss_power", "boss_lasting_power", "boss_soldiers", "boss_tier"]:
		result[key] = arrival.get(key, -1)
	for t in SNAPSHOTS:
		result["soldiers_%d" % t] = army.get("soldiers_%d" % t, 0)
		result["tier_%d" % t] = army.get("tier_%d" % t, tier)


## The army and the clock when the boss arrived.
static func _arrival(world: SimWorld) -> Dictionary:
	return {
		"boss_power": roundi(world.power),
		"boss_lasting_power": roundi(world.lasting_power),
		"boss_soldiers": world.soldier_total,
		"boss_tier": world.weapon_tier,
		"boss_at": snappedf(world.step_index * SimWorld.DT, 0.01),
	}


static func _running(world: SimWorld) -> bool:
	return world.phase == SimWorld.Phase.RUNNING or world.phase == SimWorld.Phase.BOSS
