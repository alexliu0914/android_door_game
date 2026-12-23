extends GutTest
## The prototype's framing: BASELINE and C2 as the game and R5-2 have it, C4 within its limits.

const Camera := preload("res://prototypes/infantry/r5/r5_camera.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const SPACING := 0.42
const SIZES: Array[int] = [1, 10, 30, 60, 100, 200, 300]
## Screen size, pixels to keep free at the top and at the bottom.
const SCREENS: Array = [
	[Vector2(1080.0, 1920.0), 0.0, 0.0],
	[Vector2(1080.0, 2316.0), 90.0, 48.0],
	[Vector2(1080.0, 2400.0), 90.0, 48.0],
]

var _camera: Camera


func before_each() -> void:
	_camera = Camera.new()


func test_baseline_is_the_games_camera() -> void:
	var game := BattleCamera.new()
	game.keep_aspect = Camera3D.KEEP_WIDTH
	game.fov = Camera.FOV
	add_child_autofree(game)
	for spec: Array in SCREENS:
		_camera.screen = spec[0]
		for extent: Vector2 in [Vector2.ZERO, Vector2(1.05, 2.18), Vector2(4.3, 7.275)]:
			var pull := game.pull_for(extent.y, extent.x, spec[0])
			var expected := game.rest_for(spec[0]).translated_local(Vector3(0.0, 0.0, pull))
			var plan := _camera.plan_game(extent, 1.0)
			assert_lt(plan.origin.distance_to(expected.origin), 0.001, "%s %s" % [spec[0], extent])
			assert_eq(plan.pitch, BattleCamera.PITCH_DEGREES)


func test_field_of_view_is_the_battle_scenes() -> void:
	var scene := FileAccess.get_file_as_string("res://scenes/battle.tscn")
	assert_string_contains(scene, "fov = %.1f" % Camera.FOV)


func test_easing_follows_the_games() -> void:
	var game := BattleCamera.new()
	game.keep_aspect = Camera3D.KEEP_WIDTH
	game.fov = Camera.FOV
	add_child_autofree(game)
	_camera.screen = get_viewport().get_visible_rect().size
	_camera.mode = Rules.Mode.BASELINE
	_camera.follow(1, Vector2.ZERO, 1.0, 0.0)
	for k in 30:
		game.follow(300, Vector2(3.78, 7.275), 1.0 / 60.0)
		_camera.follow(300, Vector2(3.78, 7.275), 1.0, 1.0 / 60.0)
	assert_lt(_camera.transform().origin.distance_to(game.transform.origin), 0.001)


func test_c2_frames_as_in_the_pictures() -> void:
	_camera.screen = Vector2(720.0, 1280.0)
	var rest := _camera.plan_game(Vector2.ZERO, 1.0).distance
	# army_math.Camera.pull_to for the spread the rule gives.
	var pulls := {10: 0.0, 30: 1.7270, 45: 2.9095, 100: 4.1082, 200: 6.3760, 300: 8.6437}
	for n: int in pulls:
		var plan := _camera.plan_game(_extent(n), Rules.small_spread(n, Rules.C2_SPREAD))
		assert_almost_eq(plan.distance - rest, float(pulls[n]), 0.002, "%d soldiers" % n)
	var big := _camera.plan_game(_extent(300), 1.0).origin
	assert_lt(big.distance_to(Vector3(0.0, 16.304, 14.027)), 0.005, "camera_and_spacing.json")


func test_soldier_height_agrees_with_the_measured_pictures() -> void:
	# army_scan.py, pixels of a 1080 x 1920 screen, C2.
	var measured := {10: 81.3, 30: 72.9, 100: 65.2, 300: 52.7}
	for n: int in measured:
		var plan := _camera.plan_game(_extent(n), Rules.small_spread(n, Rules.C2_SPREAD))
		assert_almost_eq(_camera.soldier_pixels(plan, n), float(measured[n]), 2.3, "%d" % n)


func test_c4_soldiers_are_as_tall_as_applied_says() -> void:
	for n in SIZES:
		_camera.mode = Rules.Mode.C2
		var usual := _camera.plan_game(_extent(n), Rules.small_spread(n, Rules.C2_SPREAD))
		var pixels := _camera.soldier_pixels(usual, n)
		_camera.mode = Rules.Mode.C4
		for factor in Camera.C4_FACTORS:
			_camera.factor = factor
			var plan := _camera.plan_c4(n)
			assert_almost_eq(_camera.soldier_pixels(plan, n) / pixels, plan.applied, 0.001)
			assert_almost_eq(plan.applied, minf(factor, plan.reachable), 0.0001)
			assert_eq(plan.requested, factor)
			assert_gt(plan.reachable, 1.0, "C2's height is always within reach")


func test_c4_keeps_every_limit() -> void:
	_camera.mode = Rules.Mode.C4
	for spec: Array in SCREENS:
		_camera.screen = spec[0]
		_camera.safe_top = spec[1]
		_camera.safe_bottom = spec[2]
		for pitch in Camera.C4_PITCHES:
			_camera.pitch = pitch
			for spread in Rules.C4_SPREADS:
				_camera.spread_at_30 = spread
				_camera.factor = 1.30
				for n in SIZES:
					_check_plan(_camera.plan_c4(n), n)


func test_c4_shows_the_whole_army_at_the_walls() -> void:
	var army := Army.new(1)
	army.set_mode(Rules.Mode.C4)
	_camera.mode = Rules.Mode.C4
	_camera.factor = 1.30
	for n in SIZES:
		for side: float in [-9.0, 9.0]:
			army.reset(n)
			army.target_x = side
			for k in 90:
				army.advance(1.0 / 60.0)
			for spec: Array in SCREENS:
				_camera.screen = spec[0]
				_camera.safe_bottom = spec[2]
				_check_army(army, _camera.plan_c4(n))


func test_warnings_and_gates_are_seen_in_time() -> void:
	var registry := DataRegistry.load_dir()
	# 18 m of range and the longest gap between two things on the road, 1.4 s at 5 m/s.
	assert_almost_eq(_camera.road_ahead(), 25.0, 0.001)
	assert_gt(_camera.road_ahead() / registry.battle.scroll_speed, 4.9, "seconds to read a gate")
	_camera.mode = Rules.Mode.C4
	for pitch in Camera.C4_PITCHES:
		_camera.pitch = pitch
		for n in SIZES:
			assert_gt(_camera.readable_road(_camera.plan_c4(n)), _camera.road_ahead())


func _check_plan(plan: Camera.Plan, n: int) -> void:
	var what := "%d soldiers, %s, %d degrees" % [n, _camera.screen, plan.pitch]
	assert_true(plan.origin.is_finite(), what)
	var covered := _camera.top_covered()
	assert_gt(_camera.project(_camera.gate_top(), plan).y, covered, "gate row, " + what)
	assert_gt(_camera.project(_camera.boss_top(), plan).y, covered, "boss, " + what)
	# The strip and the circle of a boss attack end at the army's front line or just behind it.
	for x: float in [-4.5, 4.5]:
		var at := _camera.project(Vector3(x, 0.0, 0.0), plan)
		assert_between(at.x, 0.0, _camera.screen.x, "lane edge at the front, " + what)
	assert_lt(_camera.project(Vector3.ZERO, plan).y / _camera.screen.y, 0.8401, what)


func _check_army(army: Army, plan: Camera.Plan) -> void:
	var frame := army.frame
	var screen := _camera.screen
	var widest := 0.0
	var lowest := 0.0
	var middle := 0.0
	for k in frame.figure_count:
		var x := absf(frame.x[k]) + Camera.BODY_HALF
		widest = maxf(widest, _camera.project(Vector3(x, 0.0, frame.z[k]), plan).x)
		var heel := Vector3(0.0, 0.0, frame.z[k] + Camera.BODY_HALF)
		lowest = maxf(lowest, _camera.project(heel, plan).y)
		middle = maxf(middle, frame.z[k] * 0.5)
	var what := "%d soldiers at a wall, %s" % [army.real_count(), screen]
	assert_lt(widest, screen.x, "sides, " + what)
	assert_lt(lowest, screen.y - _camera.safe_bottom + 0.5, "bottom, " + what)
	assert_lt(_camera.project(Vector3(4.5, 0.0, middle), plan).x, screen.x, "lane edge, " + what)


func _extent(n: int) -> Vector2:
	return Vector2(Rules.half_width(n), Rules.rear_z(n) - Rules.front_z(n)) * SPACING


func test_c4_follows_every_setting_and_eases_between_modes() -> void:
	_camera.mode = Rules.Mode.C2
	_camera.follow(100, _extent(100), 1.0, 0.0)
	var from := _camera.transform().origin
	_camera.mode = Rules.Mode.C4
	_camera.follow(100, _extent(100), 1.0, 1.0 / 60.0)
	var goal := _camera.plan.origin
	var first := _camera.transform().origin
	assert_between(first.distance_to(from), 0.0001, from.distance_to(goal) * 0.06, "no jump")
	for k in 240:
		_camera.follow(100, _extent(100), 1.0, 1.0 / 60.0)
	assert_lt(_camera.transform().origin.distance_to(goal), 0.001)
	assert_almost_eq(_camera.transform().basis.get_euler().x, -deg_to_rad(38.0), 0.0001)
	for setting: Array in [["pitch", 32.0], ["factor", 1.0], ["safe_bottom", 300.0]]:
		var before := _camera.plan.origin
		_camera.set(setting[0], setting[1])
		_camera.follow(100, _extent(100), 1.0, 1.0 / 60.0)
		assert_ne(_camera.plan.origin, before, setting[0])
