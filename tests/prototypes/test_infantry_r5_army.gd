extends GutTest
## The prototype's army: the real soldiers follow the game's rules, the figures follow them, and
## nothing a player sees jumps, whatever is done to it.

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_army_stats.gd")
const Watch := preload("res://tests/prototypes/infantry_r5_army_watch.gd")
const BASELINE := Rules.Mode.BASELINE
const C2 := Rules.Mode.C2
const C4 := Rules.Mode.C4
const FRAME := 1.0 / 60.0

var _army: Army


func before_all() -> void:
	_army = Army.new(9)


func before_each() -> void:
	_army.set_mode(C2)
	_army.set_c4_spread(Rules.C4_SPREAD)
	_army.ground_speed = 0.0
	_army.squeeze_inward = true


func test_real_soldiers_move_exactly_as_the_games_squad() -> void:
	var game := SimState.new(RunConfig.new(1), DataRegistry.load_dir())
	var input := SimInput.new()
	ArmyOps.add_soldiers(game, 0, 120)
	_army.reset(120)
	for step in 240:
		var target := 9.0 if step < 120 else -9.0
		if step % 20 == 10:
			_army.real.pick_scattered(3)
			for i in range(game.soldiers.count - 1, -1, -1):
				if _army.real.soldiers.hp[i] <= 0.0:
					game.soldiers.remove(i)
			game.formation_dirty = true
			_army.bury()
		_army.target_x = target
		_army.advance(FRAME)
		var reach := _army.real.slide_speed * SimState.DT
		input.lateral = clampf(target - game.squad_x, -reach, reach)
		SquadSim.run(game, input)
	var n := game.soldiers.count
	assert_eq(_army.real_count(), n)
	assert_eq(_army.real.soldiers.pos_x.slice(0, n), game.soldiers.pos_x.slice(0, n))
	assert_eq(_army.real.soldiers.pos_z.slice(0, n), game.soldiers.pos_z.slice(0, n))


func test_a_full_army_at_the_wall_is_squeezed_as_in_the_game() -> void:
	_army.reset(300)
	_army.target_x = 9.0
	_play(90)
	assert_almost_eq(_army.real.state.squad_x, 2.51, 0.005, "army_math's lane limit")
	var pushed := 0
	for i in 300:
		pushed += int(_army.real.soldiers.pos_x[i] >= _army.real.edge() - 0.0001)
	assert_eq(pushed, 64)
	# Inwards nobody stands inside another; clamped like the real ones some do.
	assert_gt(_closest_pair(), 0.25)
	_army.squeeze_inward = false
	_play(60)
	assert_lt(_closest_pair(), 0.01)


func test_baseline_draws_every_soldier_on_its_own_point() -> void:
	_army.set_mode(BASELINE)
	_army.reset(200)
	_army.target_x = 9.0
	for k in 60:
		if k % 7 == 0:
			_army.real.pick_front(2)
			_army.bury()
		_army.advance(FRAME)
		assert_eq(Stats.position_error(_army), Vector2.ZERO)
	assert_eq(_army.frame.figure_count, _army.real_count())


func test_figures_stay_near_the_soldiers_they_stand_for() -> void:
	# The nearest possible, from an optimal assignment (scipy): 0.22 to 0.41 m on average.
	var most := {
		10: Vector2(0.21, 0.34),
		30: Vector2(0.38, 0.66),
		60: Vector2(0.36, 1.30),
		100: Vector2(0.21, 0.42),
		300: Vector2(0.24, 0.62),
	}
	for n: int in most:
		_army.reset(n)
		_play(120)
		var error := Stats.position_error(_army)
		assert_lt(error.x, most[n].x, "%d soldiers, mean" % n)
		assert_lt(error.y, most[n].y, "%d soldiers, most" % n)
		assert_eq(Stats.loads(_army)[0], 0)
	_army.reset(300)
	assert_lt(Stats.outline_error(_army).y, 0.27, "the pictures' outline error")


func test_a_loss_is_seen_where_it_happens() -> void:
	_army.reset(20)
	var so := _army.real.soldiers
	var slot := _army.figure_of(7)
	var place := Vector2(_army.frame.x[slot], _army.frame.z[slot])
	var id := _army.frame.id[slot]
	_army.real.pick_ident(so.ident[7])
	_army.bury()
	_army.advance(FRAME)
	assert_eq(_army.figures.fall_count, 1)
	assert_eq(_army.figures.fall_id[0], id)
	assert_eq(Vector2(_army.figures.fall_x[0], _army.figures.fall_z[0]), place)
	assert_false(_army.frame.id.slice(0, 19).has(id))
	assert_eq(_army.real_count(), 19)


func test_a_big_army_shows_a_loss_as_a_fall_or_a_hit() -> void:
	_army.reset(300)
	var falls := 0
	for k in 9:
		_army.real.pick_scattered(1)
		var before := _army.figures.fall_count
		_army.bury()
		_army.advance(FRAME)
		var fell := _army.figures.fall_count - before
		falls += fell
		var flinching := 0
		for slot in _army.frame.figure_count:
			flinching += int(_army.frame.hit[slot] < FRAME * 0.5)
		assert_eq(fell + flinching, 1, "death %d" % k)
	assert_eq(falls, 4, "291 soldiers are 146 figures")


func test_the_reserve_refills_in_place() -> void:
	_army.reset(100)
	_army.set_reserve(10)
	for k in 10:
		_army.real.pick_scattered(1)
		_army.bury()
		_army.advance(FRAME)
	assert_eq(_army.real_count(), 100)
	assert_eq(ArmyOps.reserve_total(_army.real.state), 0)
	assert_eq(_army.figures.fall_count, 6, "61 figures for 100: six of ten are seen to fall")


func test_shots_leave_from_a_standing_figure() -> void:
	_army.reset(300)
	var shots := 0
	for k in 60:
		_army.advance(FRAME)
		for s in _army.real.shot_count:
			var slot := _army.figure_of(_army.real.shots[s])
			assert_eq(_army.frame.kick[slot], 1.0)
		shots += _army.real.shot_count
	assert_almost_eq(float(shots), 900.0, 300.0, "three shots a second each")


func test_kills_only_take_soldiers_in_their_area() -> void:
	_army.reset(200)
	var fell := _army.real.pick_rect(0.0, 2.0, 1.0, 2.0, 1.0)
	assert_gt(fell, 5)
	var so := _army.real.soldiers
	for i in so.count:
		if so.hp[i] <= 0.0:
			assert_between(so.pos_x[i], -1.2, 1.2)
			assert_between(so.pos_z[i], 0.8, 2.2)
	_army.bury()
	assert_eq(_army.real_count(), 200 - fell)


func test_changing_the_mode_eases_over() -> void:
	for n: int in [20, 60, 300]:
		_army.reset(n)
		_army.target_x = 9.0
		var watch := Watch.new()
		watch.start(_army)
		for mode: Rules.Mode in [BASELINE, C2, C4, BASELINE, C4, C2, BASELINE]:
			_army.set_mode(mode)
			for k in 13 if mode == C2 else 60:
				_army.advance(FRAME)
				watch.check(_army, FRAME)
		assert_eq(watch.problems, PackedStringArray(), "%d soldiers" % n)
		_play(120)
		assert_eq(Stats.position_error(_army), Vector2.ZERO, "back on their own points")
		_army.set_mode(C2)


func test_growing_at_the_wall_does_not_jump() -> void:
	# The game moves the squad's middle in by over a metre at once here; the figures walk.
	_army.reset(30)
	_army.target_x = 9.0
	_play(60)
	var watch := Watch.new()
	watch.start(_army)
	_army.add(270)
	var fastest := 0.0
	for k in 90:
		var before := _army.frame.squad_x
		_army.advance(FRAME)
		watch.check(_army, FRAME)
		fastest = maxf(fastest, absf(_army.frame.squad_x - before) / FRAME)
	assert_eq(watch.problems, PackedStringArray())
	assert_lt(fastest, 12.01)


func test_nothing_jumps_whatever_happens() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	_army.reset(120)
	_army.ground_speed = 5.0
	var watch := Watch.new()
	watch.start(_army)
	for k in 1500:
		if rng.randf() < 0.12:
			_do_something(rng)
		var delta := rng.randf_range(0.004, 0.04)
		_army.advance(delta)
		watch.check(_army, delta)
	assert_eq(watch.problems, PackedStringArray())
	assert_gt(watch.falls, 100)
	assert_gt(watch.appeared, 100)


func test_an_empty_field_draws_nothing() -> void:
	_army.reset(12)
	_army.real.pick_scattered(12)
	_army.bury()
	_army.advance(FRAME)
	assert_eq(_army.frame.draw_count, 0)
	assert_eq(_army.figures.fall_count, 12)
	assert_eq(Stats.position_error(_army), Vector2.ZERO)
	_army.add(5)
	_army.advance(FRAME)
	assert_eq(_army.frame.figure_count, 5)


func _do_something(rng: RandomNumberGenerator) -> void:
	var real := _army.real
	match rng.randi_range(0, 9):
		0, 1:
			_army.add(rng.randi_range(1, 60))
		2:
			real.pick_front(rng.randi_range(1, 20))
		3:
			real.pick_scattered(rng.randi_range(1, 20))
		4:
			real.pick_strip(rng.randf_range(-3.0, 3.0), 3.0, 0.35)
		5:
			real.pick_circle(rng.randf_range(-3.0, 3.0), 0.5, 2.0, 0.3)
		6:
			_army.set_mode(rng.randi_range(0, 2) as Rules.Mode)
		7:
			_army.set_c4_spread(Rules.C4_SPREADS[rng.randi_range(0, 2)])
		_:
			_army.target_x = rng.randf_range(-9.0, 9.0)
	_army.bury()


func _play(frames: int) -> void:
	for k in frames:
		_army.advance(FRAME)


func _closest_pair() -> float:
	var frame := _army.frame
	var closest := INF
	for a in frame.figure_count:
		for b in a:
			var apart := Vector2(frame.x[a] - frame.x[b], frame.z[a] - frame.z[b]).length()
			closest = minf(closest, apart)
	return closest
