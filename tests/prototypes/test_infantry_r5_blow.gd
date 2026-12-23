extends GutTest
## A boss's charge and jump as they are seen (P4-A6.0-R5-3): the fallen lie where one can see
## them, the others wait before they close up, the boss gets out of their way, and none of it
## changes who was lost.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Show := preload("res://prototypes/infantry/r5/r5_stage_show.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const FRAME := 1.0 / 60.0
const MODES: Array[Rules.Mode] = [Rules.Mode.BASELINE, Rules.Mode.C2, Rules.Mode.C4]
const EASED: Array[Rules.Mode] = [Rules.Mode.C2, Rules.Mode.C4]
const COUNTS: Array[int] = [30, 100, 200, 300]
## Half of what the boss covers: his arms to the side, his body along the lane.
const BOSS_HALF_WIDTH := 1.7
const BOSS_HALF_DEPTH := 1.0

var _army: Army
var _boss: BossDef


func before_all() -> void:
	_army = Army.new(5)
	_boss = DataRegistry.load_dir().bosses[0]


## The boss strikes a standing army; `blow` false buries the fallen as for any other loss.
func _strike(mode: Rules.Mode, n: int, x: float, jump: bool, blow: bool = true) -> int:
	_army.set_mode(mode)
	_army.reset(n)
	_play(30)
	var fell := 0
	var at := Vector2(x, _boss.jump_reach if jump else 0.0)
	if jump:
		fell = _army.real.pick_circle(at.x, at.y, _boss.jump_radius[0], _boss.jump_hit_ratio[0])
	else:
		fell = _army.real.pick_strip(at.x, _boss.strip_width[0], _boss.hit_ratio[0])
	_army.bury(Army.Blow.new(at, jump) if blow else null)
	return fell


func _play(frames: int) -> void:
	for i in frames:
		_army.advance(FRAME)


func _numbers() -> Array:
	var so := _army.real.soldiers
	var left := Array(so.ident.slice(0, so.count))
	left.sort()
	return left


func test_the_picture_changes_nobodys_fate() -> void:
	for mode in MODES:
		for jump: bool in [false, true]:
			var results: Array = []
			for blow: bool in [false, true]:
				var fell := _strike(mode, 100, 0.0, jump, blow)
				assert_eq(_army.real_count(), 100 - fell)
				assert_gt(fell, 15)
				var due := Rules.drawn_count(100 - fell, mode)
				assert_eq(_army.figures.count, due)
				assert_eq(_army.figures.fall_count, Rules.drawn_count(100, mode) - due)
				# Throwing must not use up the numbers that pick the next victims either.
				_army.real.pick_scattered(10)
				_army.bury()
				_play(60)
				results.append(_numbers())
			assert_eq(results[0], results[1], "mode %d" % mode)


func test_the_fallen_are_thrown_clear_of_the_boss_and_the_army() -> void:
	for mode in MODES:
		for n in COUNTS:
			for x: float in [0.0, 1.4]:
				for jump: bool in [false, true]:
					_strike(mode, n, x, jump)
					_check_throw("%d in mode %d, x %.1f, jump %s" % [n, mode, x, jump], x)


func _check_throw(what: String, x: float) -> void:
	var g := _army.figures
	var bodies := g.fall_count
	assert_gt(bodies, 5, what)
	var highest := 0.0
	for i in 72:
		_army.advance(FRAME)
		highest = maxf(highest, g.fall_y[0])
	assert_gt(highest, 0.35, "%s: they fly" % what)
	assert_eq(g.fall_count, bodies, "%s: and lie there for a while" % what)
	var hidden := 0
	var trodden := 0
	for k in bodies:
		assert_eq([g.fall_y[k], g.fall_scale(k)], [0.0, 1.0], what)
		assert_lte(absf(g.fall_x[k]), _army.real.edge() + 0.001, "%s: on the road" % what)
		hidden += int(absf(g.fall_x[k] - x) < BOSS_HALF_WIDTH)
		for i in _army.frame.figure_count:
			var gap := Vector2(_army.frame.x[i] - g.fall_x[k], _army.frame.z[i] - g.fall_z[k])
			trodden += int(gap.length() < 0.45)
	assert_eq(hidden, 0, "%s: nobody lies behind the boss" % what)
	assert_eq(trodden, 0, "%s: nobody stands on a body" % what)


func test_the_same_blow_throws_the_same_way_at_any_frame_rate() -> void:
	var places: Array[Vector2] = []
	for rate: float in [30.0, 60.0, 120.0]:
		_strike(Rules.Mode.C4, 100, 0.0, false)
		for i in int(rate):
			_army.advance(1.0 / rate)
		places.append(Vector2(_army.figures.fall_x[3], _army.figures.fall_z[3]))
	assert_almost_eq(places[0], places[1], Vector2.ONE * 0.001)
	assert_almost_eq(places[1], places[2], Vector2.ONE * 0.001)


func test_the_survivors_wait_and_then_close_up() -> void:
	for mode in EASED:
		for jump: bool in [false, true]:
			_strike(mode, 100, 0.0, jump)
			_army.advance(FRAME)
			var front := _front()
			var before := _places()
			for i in 22:
				_army.advance(FRAME)
			assert_eq(_places(), before, "nobody moves for 0.36 seconds")
			_play(90)
			assert_lt(_front(), front, "then they fill the front again")
			assert_lt(_front(), 0.35)


## Lines of neighbours, one for each of the many holes, brought men within 4 cm of each other.
func test_nobody_walks_through_another_while_closing_up() -> void:
	for mode in EASED:
		for n: int in [100, 200]:
			_strike(mode, n, 0.0, false)
			var closest := INF
			for i in 90:
				_army.advance(FRAME)
				closest = minf(closest, _closest_pair())
			gut.p("%d in mode %d: closest %.2f m" % [n, mode, closest])
			assert_gt(closest, 0.3, "%d in mode %d" % [n, mode])


func _places() -> Dictionary:
	var frame := _army.frame
	var out := {}
	for i in frame.figure_count:
		out[frame.id[i]] = Vector2(frame.x[i], frame.z[i])
	return out


func _front() -> float:
	var front := INF
	for i in _army.frame.figure_count:
		front = minf(front, _army.frame.z[i])
	return front


func _closest_pair() -> float:
	var places: Array = _places().values()
	var closest := INF
	for a in places.size():
		for b in a:
			closest = minf(closest, (places[a] as Vector2).distance_to(places[b]))
	return closest


func test_the_boss_does_not_stand_among_the_soldiers() -> void:
	Models.folder = "res://no_such_folder/"
	var preview: Preview = (load(PREVIEW) as PackedScene).instantiate()
	preview.manual = true
	add_child_autofree(preview)
	Models.folder = Models.FOLDER
	var stage := preview.stage()
	for mode in EASED:
		stage.set_mode(mode)
		for id: StringName in [&"boss_charge", &"boss_jump"]:
			stage.play(id, false, 100)
			while stage.army.real_count() == 100:
				stage.step(FRAME)
			var inside := 0
			while stage.is_playing():
				stage.step(FRAME)
				inside += int(_covers(stage))
			assert_lt(inside * FRAME, 0.4, "%s in mode %d" % [id, mode])


## Whether a standing soldier is inside the boss.
func _covers(stage: Stage) -> bool:
	if stage.acts._act == Show.Act.NONE:
		return false
	var frame := stage.army.frame
	var at := stage.acts._at
	for i in frame.figure_count:
		var side := absf(frame.x[i] - at.x)
		if side < BOSS_HALF_WIDTH - 0.2 and absf(frame.z[i] - at.z) < BOSS_HALF_DEPTH:
			return true
	return false
