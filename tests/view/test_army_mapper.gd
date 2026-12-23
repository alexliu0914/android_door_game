extends GutTest
## The drawn army against the real one (P4-A6.1, ARCHITECTURE.md 6.1): whole games and hand-made
## gains and losses, watched frame by frame by ArmyWatch.

const DT := SimWorld.DT

var _registry: DataRegistry
var _rules: ArmyRules


func before_all() -> void:
	_registry = DataRegistry.load_dir()
	_rules = ArmyRules.new(_registry)


func _world(extra: int, run_seed: int = 1) -> SimWorld:
	return SimWorld.new(RunConfig.new(run_seed, RunConfig.Mode.BATTLE, extra), _registry)


## The mapper on a world of n riflemen, everybody standing.
func _army(n: int) -> Array:
	var w := _world(n - 1)
	var army := ArmyMapper.new(_rules)
	army.bind(w)
	return [w, army]


func _frames(w: SimWorld, army: ArmyMapper, watch: ArmyWatch, seconds: float) -> void:
	for k in roundi(seconds / DT):
		army.update(w, 1.0, DT, 0.0, null)
		watch.check(army, w, DT)


## Plays a game with a bot, drawing `per_step` frames for every step.
func _play(bot_name: String, run_seed: int, per_step: int, seconds: float) -> ArmyWatch:
	var w := _world(0, run_seed)
	var bot := BotRunner.make_bot(bot_name, _registry, run_seed)
	var army := ArmyMapper.new(_rules)
	army.bind(w)
	var watch := ArmyWatch.new()
	watch.start(army)
	var input := SimInput.new()
	while w.step_index < seconds / DT and BotRunner._running(w):
		bot.decide(w, input)
		w.step(input)
		for k in per_step:
			var delta := DT / per_step
			var ground := w.scroll_speed * delta
			army.update(w, (k + 1.0) / per_step, delta, ground, null)
			watch.check(army, w, delta, ground)
	return watch


func test_a_new_run_stands_there_at_once() -> void:
	for n in [1, 5, 30, 31, 100, 300]:
		var made := _army(n)
		var army: ArmyMapper = made[1]
		assert_eq(army.frame.standing, ArmyGrid.drawn_count(n))
		for slot in army.frame.standing:
			assert_eq(army.frame.size[slot], 1.0)


func test_whole_games_never_jump_flicker_or_lose_anybody() -> void:
	for entry: Array in [["greedy", 106, 1], ["mediocre", 143, 2], ["greedy-nododge", 632, 1]]:
		var watch := _play(entry[0], entry[1], entry[2], 90.0)
		assert_eq(watch.problems, PackedStringArray(), "%s %d" % [entry[0], entry[1]])
		assert_gt(watch.appeared, 20)
		gut.p(
			(
				"%s %d: mean %.2f p95 %.2f max %.2f m, far %.1f s, idle %d, %d falls"
				% [
					entry[0],
					entry[1],
					watch.mean_error,
					watch.percentile(0.95),
					watch.worst_error,
					watch.longest_far,
					watch.most_idle,
					watch.falls
				]
			)
		)


func test_gains_and_losses_of_every_size_stay_smooth() -> void:
	for change: Array in [
		[1, 299],
		[29, 1],
		[30, 1],
		[31, -1],
		[32, -2],
		[99, 1],
		[100, 1],
		[101, -1],
		[299, 1],
		[300, -1],
		[300, -200],
		[300, -299],
		[5, 5],
		[61, -40]
	]:
		var made := _army(change[0])
		var w: SimWorld = made[0]
		var army: ArmyMapper = made[1]
		var watch := ArmyWatch.new()
		watch.start(army)
		_change(w, change[1])
		_frames(w, army, watch, 1.5)
		var after: int = change[0] + change[1]
		assert_eq(watch.problems, PackedStringArray(), "%s" % [change])
		assert_eq(army.frame.standing, ArmyGrid.drawn_count(after), "%s" % [change])
		var fewer := ArmyGrid.drawn_count(change[0]) - ArmyGrid.drawn_count(after)
		assert_eq(watch.falls, maxi(fewer, 0), "as many go down as are no longer drawn")


func test_a_loss_that_frees_no_figure_is_seen_as_a_hit() -> void:
	var made := _army(300)
	var watch := ArmyWatch.new()
	watch.start(made[1])
	var n := 300
	while ArmyGrid.drawn_count(n - 1) < ArmyGrid.drawn_count(n):
		n -= 1
	_change(made[0], n - 300)
	_frames(made[0], made[1], watch, 0.2)
	var falls := watch.falls
	watch.hits = 0
	_change(made[0], -1)
	_frames(made[0], made[1], watch, 0.2)
	assert_eq(watch.falls, falls, "nobody goes down")
	assert_eq(watch.hits, 1, "one figure is hit")


func test_who_is_not_concerned_stays_where_he_is() -> void:
	var made := _army(300)
	var army: ArmyMapper = made[1]
	var before := _places(army)
	_change(made[0], -4)
	army.update(made[0], 1.0, DT, 0.0, null)
	for k in 60:
		army.update(made[0], 1.0, DT, 0.0, null)
	var after := _places(army)
	var moved := 0
	for id: int in after:
		if (after[id] as Vector2).distance_to(before[id]) > 0.3:
			moved += 1
	assert_lt(moved, 40, "a line of neighbours steps up, not the whole army")


func test_mixed_troops_keep_their_bands_in_every_share() -> void:
	for shot in [1, 2, 5, 20, 60, 150, 299]:
		var w := _world(0)
		var st := SimTestKit.state(w)
		ArmyOps.add_soldiers(st, 1, shot)
		ArmyOps.add_soldiers(st, 0, 300 - 1 - shot)
		SimTestKit.run(w, 60, SimTestKit.input(0.0, 0, true))
		var army := ArmyMapper.new(_rules)
		army.bind(w)
		var watch := ArmyWatch.new()
		watch.start(army)
		_frames(w, army, watch, 1.0)
		assert_eq(watch.problems, PackedStringArray(), "%d shotguns" % shot)
		var rear_shot := -INF
		var front_rifle := INF
		for i in army.frame.standing:
			if army.frame.kind[i] == 1:
				rear_shot = maxf(rear_shot, army.frame.z[i])
			else:
				front_rifle = minf(front_rifle, army.frame.z[i])
		assert_lte(rear_shot, front_rifle + 0.05, "shotguns in front")


func test_mixed_troops_survive_losses_and_gains_without_changing_coats() -> void:
	var w := _world(149)
	ArmyOps.add_soldiers(SimTestKit.state(w), 1, 40)
	var army := ArmyMapper.new(_rules)
	army.bind(w)
	var watch := ArmyWatch.new()
	watch.start(army)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 60:
		if k % 3 == 0:
			ArmyOps.add_soldiers(SimTestKit.state(w), k % 2, rng.randi_range(1, 12))
		else:
			_change(w, -rng.randi_range(1, 14))
		_frames(w, army, watch, 0.1)
	assert_eq(watch.problems, PackedStringArray())


func test_an_army_that_grows_at_the_wall_glides_and_the_thumb_has_no_delay() -> void:
	var made := _army(1)
	var w: SimWorld = made[0]
	var army: ArmyMapper = made[1]
	w.step(SimTestKit.input(4.0))
	army.update(w, 1.0, DT, 0.0, null)
	assert_almost_eq(army.frame.squad_x, w.squad_x, 1e-5, "a push of the thumb shows at once")
	ArmyOps.add_soldiers(SimTestKit.state(w), 0, 199)
	var fastest := 0.0
	for k in 60:
		var before := army.frame.squad_x
		w.step(SimTestKit.input(0.0, 0, true))
		army.update(w, 1.0, DT, 0.0, null)
		fastest = maxf(fastest, absf(army.frame.squad_x - before) / DT)
	assert_lt(fastest, ArmyFrame.CATCH_UP_SPEED + 0.5, "no jump back from the wall")
	assert_almost_eq(army.frame.squad_x, w.squad_x, 1e-4, "and it ends where the game has it")


func test_a_push_in_an_earlier_step_of_the_frame_glides_too() -> void:
	for alpha: float in [0.1, 0.5, 1.0]:
		var made := _army(1)
		var w: SimWorld = made[0]
		var army: ArmyMapper = made[1]
		w.step(SimTestKit.input(4.0))
		army.update(w, 1.0, DT, 0.0, null)
		ArmyOps.add_soldiers(SimTestKit.state(w), 0, 199)
		for k in 40:
			var before := army.frame.squad_x
			for step in 2:
				w.step(SimTestKit.input(0.0, 0, true))
			army.update(w, alpha, DT * 2.0, 0.0, null)
			var moved := before - army.frame.squad_x
			var most := ArmyFrame.CATCH_UP_SPEED * DT * 2.0 + 0.01
			assert_between(moved, -1e-4, most, "alpha %s, frame %d" % [alpha, k])


func test_a_newcomer_falls_at_the_size_it_had() -> void:
	var made := _army(10)
	var army: ArmyMapper = made[1]
	_change(made[0], 10)
	army.update(made[0], 1.0, DT, 0.0, null)
	army.update(made[0], 1.0, DT, 0.0, null)
	var drawn := {}
	for i in army.frame.standing:
		drawn[army.frame.id[i]] = Vector2(army.frame.size[i], army.frame.z[i])
	_change(made[0], -20)
	army.update(made[0], 1.0, 0.0, 0.0, null)
	assert_between(army.bodies.count, 11, 19, "whoever nobody has seen yet leaves no body")
	for i in army.frame.count:
		var was: Vector2 = drawn[army.frame.id[i]]
		assert_almost_eq(army.frame.size[i], was.x, 0.001)
		assert_almost_eq(army.frame.z[i], was.y, 0.001)


func test_a_blow_throws_its_victims_and_nobody_else() -> void:
	for shot in [5, 15, 30]:
		var w := _world(0)
		ArmyOps.add_soldiers(SimTestKit.state(w), 1, shot)
		ArmyOps.add_soldiers(SimTestKit.state(w), 0, 59 - shot)
		SimTestKit.run(w, 60, SimTestKit.input(0.0, 0, true))
		var army := ArmyMapper.new(_rules)
		army.bind(w)
		_change(w, -12)
		ArmyOps.add_soldiers(SimTestKit.state(w), 0, 3)
		var cue := ArmyMapper.Cue.new()
		cue.blow = ArmyBlow.new(Vector2.ZERO, false)
		army.update(w, 1.0, DT, 0.0, cue)
		assert_gt(army.bodies.count, 0)
		for k in army.bodies.count:
			assert_eq(army.bodies.air[k] > 0.0, army.bodies.fell(k), "%d shotguns" % shot)


func test_a_restart_begins_clean() -> void:
	var made := _army(200)
	var army: ArmyMapper = made[1]
	_change(made[0], -120)
	army.update(made[0], 1.0, DT, 0.0, null)
	assert_gt(army.bodies.count, 0)
	var w := _world(0)
	army.bind(w)
	assert_eq([army.frame.count, army.bodies.count, army.frame.id[0]], [1, 0, 1])
	assert_eq(army.frame.squad_x, 0.0)


func test_a_wiped_out_army_leaves_nobody_standing() -> void:
	var made := _army(80)
	_change(made[0], -80)
	var army: ArmyMapper = made[1]
	var watch := ArmyWatch.new()
	watch.start(army)
	_frames(made[0], army, watch, 2.0)
	assert_eq([army.frame.standing, army.frame.count], [0, 0])
	assert_eq(watch.falls, ArmyGrid.drawn_count(80))
	assert_eq(army.shooter_near(0.0, 0.0, 0, 0.0), ArmyFigures.NOBODY)


static func _places(army: ArmyMapper) -> Dictionary:
	var out := {}
	for i in army.frame.standing:
		out[army.frame.id[i]] = Vector2(army.frame.x[i], army.frame.z[i])
	return out


## Adds n soldiers, or takes the foremost -n away, without a reserve.
func _change(w: SimWorld, n: int) -> void:
	var st := SimTestKit.state(w)
	if n > 0:
		ArmyOps.add_soldiers(st, 0, n)
		return
	var order := range(st.soldiers.count)
	var at := st.soldiers.pos_z
	order.sort_custom(func(a: int, b: int) -> bool: return at[a] < at[b])
	for k in -n:
		st.soldiers.hp[order[k]] = 0.0
	CleanupSim.run(st)
