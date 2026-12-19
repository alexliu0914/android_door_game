extends GutTest
## Boss fights on the real data stay short whoever reaches them (D24, second phone round): a weak
## army that cannot kill the boss falls to the enraged charges within seconds instead of dodging
## for minutes (seed 124 once took 202 s), and a strong army still kills it quickly. The greedy bot
## dodges every warned charge it can. P4-A2 (D27) moved the time pressure from 8 s to 20 s and the
## full enrage from 14 s to 26 s, so the weak army's limit is 40 s: a guard against the extreme
## case, not the goal (the normal boss fight aims at a median of 15-18 s). P4-A5 (D32) lets the
## boss's hit points grow faster with the army's power (exponent 0.85) and makes losses cost fire
## power, so a full field with the top weapon now needs 15-22 s: its limit is 22 s.

const LIMIT_STEPS := 7200


func _fight(soldiers: int, tier: int) -> Array:
	var reg := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(124), reg)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, 0, soldiers - 1)
	st.weapon_tier = tier
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	var bot := BotRunner.make_bot("greedy", reg, 124)
	var start := w.step_index
	while w.phase == SimWorld.Phase.BOSS and w.step_index - start < LIMIT_STEPS:
		bot.decide(w, input)
		w.step(input)
	return [w.phase, (w.step_index - start) * SimWorld.DT]


func test_a_weak_army_is_beaten_within_forty_seconds() -> void:
	var result := _fight(30, 0)
	assert_eq(result[0], SimWorld.Phase.LOST)
	assert_lt(result[1], 40.0, "not minutes of dodging")


func test_a_strong_army_kills_the_boss_quickly() -> void:
	var result := _fight(300, 3)
	assert_eq(result[0], SimWorld.Phase.WON)
	assert_lt(result[1], 22.0)
