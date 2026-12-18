extends GutTest
## Playtest bots (P3-7, TEST_PLAN.md section 4): they only produce SimInput, move no faster than a
## finger, pick gates by their strategy, stay out of a warned boss strip until the charge lands,
## and a whole bot run is reproducible from its seed.

const COUNT := GateEffect.Kind.COUNT


func _world(extra: int = 0) -> SimWorld:
	return SimTestKit.world({"units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 1, extra)


func test_greedy_heads_for_the_most_valuable_gate_of_the_next_row() -> void:
	var w := _world()
	SimTestKit.put_gate(w, COUNT, 1.0, -20.0, Vector2(-4.5, -1.5))
	SimTestKit.put_gate(w, COUNT, 9.0, -20.0, Vector2(1.5, 4.5))
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	assert_almost_eq(bot.choose_x(w), 3.0, 1e-4)


func test_greedy_ignores_a_row_further_away() -> void:
	var w := _world()
	SimTestKit.put_gate(w, COUNT, 1.0, -10.0, Vector2(-4.5, -1.5), 0)
	SimTestKit.put_gate(w, COUNT, 2.0, -10.0, Vector2(1.5, 4.5), 0)
	SimTestKit.put_gate(w, COUNT, 50.0, -25.0, Vector2(-4.5, 4.5), 1)
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	assert_almost_eq(bot.choose_x(w), 3.0, 1e-4, "the nearer row's best gate")


func test_an_unbreakable_seal_is_worth_nothing() -> void:
	var w := _world()
	var sealed := SimTestKit.put_gate(w, COUNT, 50.0, -20.0, Vector2(-4.5, -1.5))
	SimTestKit.state(w).gates.seal_hp[sealed] = 1e9
	SimTestKit.put_gate(w, COUNT, 1.0, -20.0, Vector2(1.5, 4.5))
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	assert_almost_eq(bot.choose_x(w), 3.0, 1e-4)


func test_a_bot_moves_no_faster_than_a_finger() -> void:
	var w := _world()
	SimTestKit.put_gate(w, COUNT, 9.0, -20.0, Vector2(1.5, 4.5))
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	var input := SimInput.new()
	bot.decide(w, input)
	assert_almost_eq(input.lateral, Bot.MAX_SPEED * SimWorld.DT, 1e-6)


func test_bots_dodge_a_warned_charge_until_it_lands() -> void:
	var w := _world(3)
	var skip := SimInput.new()
	skip.skip_to_boss = true
	w.step(skip)
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	var input := SimInput.new()
	var start := w.soldier_total
	var seen_charge := false
	for k in 1200:
		bot.decide(w, input)
		w.step(input)
		if w.boss.state == BossSim.State.CHARGE:
			seen_charge = true
			assert_gt(
				absf(w.squad_x - w.boss.target_x), w.boss.strip_width * 0.5, "out of the strip"
			)
		if seen_charge and w.boss.state == BossSim.State.RECOVER:
			break
	assert_true(seen_charge)
	assert_eq(w.soldier_total, start, "the charge missed")


func test_mediocre_only_looks_again_every_half_second() -> void:
	var w := _world()
	SimTestKit.put_gate(w, COUNT, 9.0, -20.0, Vector2(1.5, 4.5))
	var bot := MediocreBot.new(SimTestKit.state(w).registry, 1)
	var first := bot.choose_x(w)
	var g := SimTestKit.state(w).gates
	while g.count > 0:
		g.remove(g.count - 1)
	SimTestKit.put_gate(w, COUNT, 9.0, -20.0, Vector2(-4.5, -1.5), 1)
	assert_eq(bot.choose_x(w), first, "still the old target")
	for k in 30:
		bot.choose_x(w)
	assert_almost_eq(bot.choose_x(w), -3.0, 1e-4, "after half a second it sees the new row")


func test_a_bot_run_is_reproducible_from_its_seed() -> void:
	var reg := DataRegistry.load_dir()
	# Cut short well before the 45 s level's boss and before most early deaths.
	var a := BotRunner.play("mediocre", "", 7, reg, 8.0)
	var b := BotRunner.play("mediocre", "", 7, reg, 8.0)
	# Compared as text: growth gates with no comparable safe gain carry NAN, and NAN != NAN.
	assert_eq(var_to_str(a), var_to_str(b))
	assert_eq(a["seconds"], 8.0)
	assert_false(a["ended"], "8 s is before the boss")


func test_a_bot_aims_where_the_sim_takes_its_gate_for_a_squeezed_army() -> void:
	# An army wider than a gate picks by its place within its reach, and squeezing against the
	# wall widens that reach (SquadSim.lane_limit): the bot must aim with the same reach.
	var w := SimTestKit.world(
		{"units.units.0.damage": 0, "battle.squad.squeeze_ratio": 0.5},
		RunConfig.Mode.BATTLE,
		1,
		199
	)
	w.step(SimTestKit.input())
	var s := SimTestKit.state(w)
	assert_gt(s.formation_extent, 3.0, "wider than a gate")
	var gates: Array[int] = []
	for span: Vector2 in [Vector2(-4.5, -1.5), Vector2(-1.5, 1.5), Vector2(1.5, 4.5)]:
		gates.append(SimTestKit.put_gate(w, COUNT, 1.0, -20.0, span))
	for k in gates.size():
		var centre := -3.0 + 3.0 * k
		s.squad_x = Bot.squad_x_for_gate(w, centre, 3.0)
		assert_eq(GateSim.pick(s, 0), gates[k], "aimed at the gate centred at %s" % centre)


func test_greedy_shoots_through_the_barrel_that_pays_most() -> void:
	var w := _world()
	var crates := SimTestKit.state(w).crates
	crates.add(-3.0, 1.4, -5.0, 5.0, CrateReward.Kind.NONE, 0.0)
	crates.add(0.0, 1.4, -5.0, 5.0, CrateReward.Kind.COUNT, 3.0)
	crates.add(3.0, 1.4, -5.0, 5.0, CrateReward.Kind.WEAPON, 1.0)
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	assert_almost_eq(bot.choose_x(w), 3.0, 1e-4, "the weapon upgrade")


func test_a_squeezed_army_dodges_as_far_as_it_can_reach() -> void:
	# Against the wall a squeezed formation lets the centre go past lane edge minus its extent
	# (SquadSim.lane_limit): a wide army only clears a 3 m strip by going that far.
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.damage": 0,
				"battle.squad.shape": "circle",
				"battle.squad.formation_spacing": 0.42,
				"battle.squad.squeeze_ratio": 0.5,
				"bosses.bosses.0.phases.0.strip_width": 3.0,
			},
			RunConfig.Mode.BATTLE,
			1,
			59
		)
	)
	var skip := SimInput.new()
	skip.skip_to_boss = true
	w.step(skip)
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	var input := SimInput.new()
	var start := w.soldier_total
	var seen_charge := false
	for k in 1200:
		bot.decide(w, input)
		w.step(input)
		seen_charge = seen_charge or w.boss.state == BossSim.State.CHARGE
		if seen_charge and w.boss.state == BossSim.State.RECOVER:
			break
	assert_true(seen_charge)
	assert_eq(w.soldier_total, start, "the whole army cleared the strip")


func test_a_gate_row_nearer_than_the_barrel_row_is_taken_first() -> void:
	# The barrel row further back must not pull the squad through the nearer row's worse gate.
	var w := _world()
	SimTestKit.put_gate(w, COUNT, -15.0, -5.0, Vector2(-4.5, 0.0))
	SimTestKit.put_gate(w, COUNT, 3.0, -5.0, Vector2(0.0, 4.5))
	var crates := SimTestKit.state(w).crates
	crates.add(-3.0, 1.4, -12.0, 5.0, CrateReward.Kind.WEAPON, 1.0)
	crates.add(0.0, 1.4, -12.0, 5.0, CrateReward.Kind.NONE, 0.0)
	crates.add(3.0, 1.4, -12.0, 5.0, CrateReward.Kind.NONE, 0.0)
	var bot := GreedyBot.new(SimTestKit.state(w).registry)
	assert_almost_eq(bot.choose_x(w), 2.25, 1e-4, "the +3 gate, not the weapon barrel behind")


func test_a_bot_run_reports_its_schedule_gates_and_boss_figures() -> void:
	var reg := DataRegistry.load_dir()
	var r := BotRunner.play("greedy", "", 3, reg, 20.0)
	var rows: int = r["gate_rows"] + r["barrel_rows"] + r["spike_traps"]
	assert_eq((r["event_gaps"] as Array).size(), rows - 1, "one gap between each two entries")
	assert_eq((r["gate_gaps"] as Array).size(), r["gate_rows"] - 1)
	assert_eq((r["layout"] as String).length(), BotStats.LAYOUT_ENTRIES)
	assert_lte(r["negative_flipped"], r["negative_growth_passed"])
	assert_lte(r["growth_passed"], r["gates_passed"])
	assert_eq(r["boss_attacks"], -1, "no boss within 20 s")


func test_stats_match_a_passed_gate_to_its_own_row_not_a_later_one() -> void:
	# Two rows with the same gate centre: the plain front one is passed, the growth one behind is not.
	var w := SimTestKit.world({"units.units.0.damage": 0, "battle.arena.scroll_speed": 3.0})
	SimTestKit.put_gate(w, COUNT, 2.0, -0.5, Vector2(-4.5, 4.5), 0)
	SimTestKit.put_growth_gate(w, COUNT, -10.0, 1.0, 20, 1e6, -6.0, Vector2(-4.5, 4.5), 1)
	var stats := BotStats.new()
	var events := SimEventBuffer.new()
	for k in 30:
		stats.before_step(w)
		w.step(SimTestKit.input())
		events = w.drain_events(events)
		stats.after_step(w, events)
	var r := {}
	stats.add_to(r, w)
	assert_eq(r["gates_passed"], 1)
	assert_eq(r["growth_passed"], 0, "the plain gate, not the growth gate behind it")


func test_bots_step_out_of_a_warned_jump_circle() -> void:
	# P4-A: a small squad can leave the circle; both bots do, the mediocre one only a look later.
	for name in BotRunner.BOTS:
		var o := SimTestKit.boss_moves()
		o["units.units.0.damage"] = 0
		var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 3)
		var reg := SimTestKit.state(w).registry
		var skip := SimInput.new()
		skip.skip_to_boss = true
		w.step(skip)
		var bot := BotRunner.make_bot(name, reg, 1)
		var input := SimInput.new()
		input.boss_attack = BossAttack.Force.JUMP
		var start := w.soldier_total
		var landed := false
		for k in 1200:
			bot.decide(w, input)
			w.step(input)
			landed = SimTestKit.drain(w).count_of(SimEventBuffer.Kind.BOSS_JUMP_LANDED) > 0
			if landed:
				break
		assert_true(landed, name)
		assert_eq(w.soldier_total, start, "%s cleared the circle" % name)


func test_a_no_dodge_bot_stays_in_a_warned_jump_circle() -> void:
	# P4-A4 control: the same squad as above, but the -nododge bot ignores the warning, so the jump
	# takes soldiers; BossStats logs the landed attack with the army's power before and after.
	for name in BotRunner.BOTS:
		var o := SimTestKit.boss_moves()
		o["units.units.0.damage"] = 0
		var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 3)
		var reg := SimTestKit.state(w).registry
		var skip := SimInput.new()
		skip.skip_to_boss = true
		var stats := BossStats.new(reg)
		w.step(skip)
		stats.after_step(w, SimTestKit.drain(w))
		assert_true(BotRunner.is_bot(name + BotRunner.NO_DODGE))
		var bot := BotRunner.make_bot(name + BotRunner.NO_DODGE, reg, 1)
		var input := SimInput.new()
		input.boss_attack = BossAttack.Force.JUMP
		var start := w.soldier_total
		var events := SimEventBuffer.new()
		var landed := false
		for k in 1200:
			bot.decide(w, input)
			w.step(input)
			events = w.drain_events(events)
			stats.after_step(w, events)
			landed = events.count_of(SimEventBuffer.Kind.BOSS_JUMP_LANDED) > 0
			if landed:
				break
		assert_true(landed, name)
		assert_lt(w.soldier_total, start, "%s stood in the circle" % name)
		var r := {}
		stats.add_to(r, w)
		var log: Array = r.get("boss_hit_log", [])
		assert_eq(log.size(), 1, name)
		if log.size() == 1:
			assert_eq(log[0][1], start - w.soldier_total, "%s: knocked as logged" % name)


func test_boss_stats_count_each_attack_and_its_standing_still_loss() -> void:
	var reg := DataRegistry.load_dir()
	var r := BotRunner.play("greedy", "", 105, reg, 120.0)
	assert_gte(r["boss_seconds"], 0.0, "seed 105 reaches the boss")
	var attacks: Dictionary = r["boss_attack_stats"]
	var warned := 0
	for kind: String in attacks:
		warned += attacks[kind]["warned"]
	assert_eq(warned, r["boss_attacks"])
	assert_eq((r["boss_order"] as String).length(), warned)
	for kind: String in attacks:
		var a: Dictionary = attacks[kind]
		assert_lte(a["hit"], a["warned"])
		if a["still_known"] > 0:
			assert_gte(a["still_knocked"], 0)


func test_boss_stats_keep_a_cancelled_attack_out_of_the_dodges() -> void:
	# PR #5 review: an attack the boss's death cancelled counted as a dodge. It is now reported
	# apart and the landed count is what rates and averages use.
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 11)
	var reg := SimTestKit.state(w).registry
	var input := SimInput.new()
	input.skip_to_boss = true
	input.boss_attack = BossAttack.Force.JUMP
	var stats := BossStats.new(reg)
	var events := SimEventBuffer.new()
	for k in 600:
		if w.boss.state == BossSim.State.TELEGRAPH:
			BossSim.damage(SimTestKit.state(w), 1e9, 0.0, 0.0)
		w.step(input)
		input.skip_to_boss = false
		events = w.drain_events(events)
		stats.after_step(w, events)
		if w.phase != SimWorld.Phase.BOSS:
			break
	var r := {}
	stats.add_to(r, w)
	var jump: Dictionary = r["boss_attack_stats"]["jump"]
	assert_eq(jump["warned"], 1)
	assert_eq(jump["cancelled"], 1)
	assert_eq(jump["resolved"], 0)
	assert_eq(jump["hit"], 0)


func test_growth_stats_follow_the_army_and_each_growth_gate() -> void:
	# P4-A1.5: army samples, milestones, sources and each growth gate's fate, for balance work.
	var reg := DataRegistry.load_dir()
	var r := BotRunner.play("greedy", "", 105, reg, 31.0)
	var army: Dictionary = r["army_at"]
	for t in ["5", "10", "15", "20", "25", "30"]:
		assert_true(army.has(t), "sampled at %s s" % t)
		assert_eq((army[t] as Array).size(), 2, "field and reserve")
	assert_false(army.has("35"), "not past the run's end")
	assert_gt(float(r["sources"].get("crate", 0.0)), 0.0, "barrels gave soldiers")
	var gates: Array = r["growth_gates"]
	assert_gt(gates.size(), 0)
	for g: Dictionary in gates:
		if g["chosen"]:
			assert_true(g.has("gain"))
		for name in ["pos_share", "beat_share", "top_share"]:
			if g.has(name):
				assert_between(float(g[name]), 0.0, 1.0, name)


func test_fill_watch_reads_the_rate_of_a_bar_being_shot() -> void:
	# P4-A1.5: the bot judges growth gates by how fast their bars fill, not by their durability.
	var w := _world()
	var gi := SimTestKit.put_growth_gate(w, COUNT, -10.0, 1.0, 21, 1e9, -6.0)
	var st := SimTestKit.state(w)
	var watch := FillWatch.new()
	assert_almost_eq(watch.rate_of(w, gi), FillWatch.PRIOR, 1e-6, "no gate watched yet")
	watch.observe(w)
	# Raise the bar by 5 of its 20 steps over one second: 0.25 progress a second.
	SimTestKit.run(w, 60)
	st.gates.level[gi] = 5
	watch.observe(w)
	assert_almost_eq(watch.rate_of(w, gi), 0.25, 1e-3)
	assert_gt(watch.average, FillWatch.PRIOR - 0.06, "experience moves towards what it saw")
	assert_lt(watch.average, FillWatch.PRIOR)
