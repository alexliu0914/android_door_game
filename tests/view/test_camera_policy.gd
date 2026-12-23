extends GutTest
## The camera's choice per screen (P4-A6.1): whatever is chosen keeps the player's time to react,
## shows the boss, its warnings and the whole army, at every army size and under a full shake.
## Every place on screen is asked of a real Camera3D in a viewport of that size, not of the maths
## that made the choice.

const HUD := 290.0
const HEIGHTS: PackedInt32Array = [2400, 2316, 1920, 1620, 1440]
const SAFE_AREAS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(80.0, 0.0), Vector2(90.0, 48.0), Vector2(120.0, 60.0)
]
const WALL_SIZES: PackedInt32Array = [1, 2, 7, 10, 19, 30, 45, 61, 80, 100, 131, 200, 300]
## Widest and tallest the soldier model gets over its marching and firing clips.
const FIGURE_HALF := 0.23
const FIGURE_TOP := 0.87
const TOLERANCE := 0.5

var _registry: DataRegistry
var _framing: CameraFraming
var _policy: CameraPolicy
var _view: SubViewport
var _camera: Camera3D


func before_all() -> void:
	_registry = DataRegistry.load_dir()


func before_each() -> void:
	_framing = CameraFraming.new(CameraFraming.Scene.from_registry(_registry))
	_view = SubViewport.new()
	_camera = Camera3D.new()
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.fov = CameraFraming.FOV
	_view.add_child(_camera)
	add_child_autofree(_view)


func test_scene_constants_come_from_the_data() -> void:
	var scene := _framing.scene
	var battle := _registry.battle
	var boss := _registry.bosses[0]
	assert_eq(scene.lane_width, battle.lane_width)
	assert_eq(scene.spawn_z, battle.spawn_z)
	assert_eq(scene.boss_home_z, boss.home_z)
	assert_almost_eq(scene.boss_near_z, -boss.near_gap - boss.depth * 0.5, 0.0001)
	# 18 m of range and the longest gap between two things on the road, 1.4 s at 5 m/s.
	assert_almost_eq(scene.road_ahead, 25.0, 0.001)
	assert_almost_eq(scene.gate_height, GateSlot.HEIGHT, 0.0001)


func test_the_choice_belongs_to_the_screen() -> void:
	var expected := {
		"2400 0/0": CameraPolicy.Kind.C4,
		"2316 90/48": CameraPolicy.Kind.C4,
		"2316 120/60": CameraPolicy.Kind.C4,
		"1920 0/0": CameraPolicy.Kind.C4_FLAT,
		"1920 120/60": CameraPolicy.Kind.PULLED,
		"2160 0/0": CameraPolicy.Kind.C4,
		"1620 0/0": CameraPolicy.Kind.PULLED,
		"1620 80/0": CameraPolicy.Kind.PULLED,
		"1440 0/0": CameraPolicy.Kind.PULLED,
	}
	for key: String in expected:
		var parts := key.split(" ")
		var safe := parts[1].split("/")
		_choose(int(parts[0]), Vector2(float(safe[0]), float(safe[1])))
		assert_eq(_policy.kind, expected[key], key)
		assert_eq(_policy.pitch, 38.0 if _policy.kind == CameraPolicy.Kind.C4 else 32.0, key)


func test_pitch_never_moves_with_the_army() -> void:
	for height in HEIGHTS:
		_choose(height, SAFE_AREAS[1])
		for n in range(0, 302):
			assert_eq(rad_to_deg(_policy.plan(n).angle), _policy.pitch)


func test_gates_are_read_as_early_as_with_the_shipped_camera() -> void:
	_on_every_screen(_check_gates)


func test_the_boss_stands_below_the_hud() -> void:
	_on_every_screen(_check_boss)


func test_the_boss_warnings_are_in_view() -> void:
	_on_every_screen(_check_warnings)


func test_the_rearmost_figure_is_whole() -> void:
	_on_every_screen(_check_heels)


func test_the_army_is_whole_at_either_wall() -> void:
	for height in HEIGHTS:
		# The sides do not depend on what is covered at the top; the choice does.
		for safe in [SAFE_AREAS[0], SAFE_AREAS[3]]:
			_choose(height, safe)
			for n in WALL_SIZES:
				_check_walls(n)


func test_soldiers_are_taller_than_with_the_shipped_camera() -> void:
	_choose(2316, SAFE_AREAS[2])
	for n: int in [1, 100, 300]:
		var gain := (
			_framing.soldier_pixels(_policy.plan(n), n)
			/ _framing.soldier_pixels(_policy.shipped(n), n)
		)
		assert_gt(gain, 1.15, "%d soldiers" % n)


## Fails when the fallback goes: on a short screen the plain C4 camera hides the road.
func test_a_short_screen_does_not_get_the_plain_c4() -> void:
	for spec: Array in [[1440, SAFE_AREAS[0]], [1620, SAFE_AREAS[1]], [1920, SAFE_AREAS[3]]]:
		_choose(spec[0], spec[1])
		var plain := _policy.plain(CameraPolicy.STEEP)
		assert_false(_policy.keeps_limits(plain), "%s: plain C4 costs time to react" % [spec])
		assert_ne(_policy.kind, CameraPolicy.Kind.C4)
		var worst := INF
		for n in range(1, 301):
			var usual := _framing.readable_road(_policy.shipped(n))
			var loss := usual - _framing.readable_road(plain[n - 1])
			worst = minf(worst, -loss)
			assert_lt(usual - _framing.readable_road(_policy.plan(n)), 1.5 + 0.002)
		assert_lt(worst, -1.5, "%s: the plain C4 loses more than 0.3 s" % [spec])


## Measured by an independent review of the prototype: metres of road, shipped and plain C4.
func test_readable_road_agrees_with_the_review() -> void:
	var measured := [
		[2316, 0.0, 40.0, 40.0],
		[1920, 0.0, 40.0, 40.0],
		[1920, 80.0, 40.0, 38.62],
		[1620, 80.0, 36.0, 17.93],
		[1440, 0.0, 31.17, 16.20],
	]
	# The prototype did not yet keep a warned circle whole behind a small army.
	_framing.scene.warned_rear = 0.0
	for row: Array in measured:
		_choose(row[0], Vector2(row[1], 0.0))
		var plain := _policy.plain(CameraPolicy.STEEP)
		var usual := INF
		var close := INF
		for n in range(1, 301):
			usual = minf(usual, _framing.readable_road(_policy.shipped(n)))
			close = minf(close, _framing.readable_road(plain[n - 1]))
		assert_almost_eq(usual, float(row[2]), 0.006, "shipped, %s" % [row])
		assert_almost_eq(close, float(row[3]), 0.006, "plain C4, %s" % [row])


## Where even the shipped camera cannot show the road below the HUD, it stays as it was.
func test_a_hopeless_screen_keeps_the_shipped_camera() -> void:
	_choose(700, SAFE_AREAS[3])
	assert_eq(_policy.kind, CameraPolicy.Kind.SHIPPED)
	assert_eq(_policy.name(), "original")
	for n: int in [1, 300]:
		assert_almost_eq(_policy.plan(n).distance, _policy.shipped(n).distance, 0.0001)


func _choose(height: int, safe: Vector2) -> void:
	_view.size = Vector2i(1080, height)
	_framing.set_screen(Vector2(1080.0, height), safe.x, safe.y, HUD)
	_policy = CameraPolicy.new(_framing)


## Calls check(n, message) for every screen, safe area and army size.
func _on_every_screen(check: Callable) -> void:
	for height in HEIGHTS:
		for safe in SAFE_AREAS:
			_choose(height, safe)
			var failed := ""
			for n in range(1, 301):
				var problem: String = check.call(n)
				if failed.is_empty() and not problem.is_empty():
					failed = "%d soldiers: %s" % [n, problem]
			assert_eq(failed, "", "%d high, %s, %s" % [height, safe, _policy.name()])


## The camera of this plan, jolted by a shake of so many metres.
func _look(plan: CameraFraming.Plan, jolt := Vector2.ZERO) -> void:
	_camera.transform = plan.transform().translated_local(Vector3(jolt.x, jolt.y, 0.0))


## Pixels between the HUD and a point below it.
func _under_hud(point: Vector3) -> float:
	return _camera.unproject_position(point).y - _framing.safe_top - HUD


## Metres from which a gate row is whole below the HUD, found by walking up the road.
func _read_from() -> float:
	var near := 0.0
	var far := -_framing.scene.spawn_z
	if _under_hud(Vector3(0.0, GateSlot.HEIGHT, -far)) >= 0.0:
		return far
	for k in 16:
		var middle := (near + far) * 0.5
		if _under_hud(Vector3(0.0, GateSlot.HEIGHT, -middle)) >= 0.0:
			near = middle
		else:
			far = middle
	return near


func _check_gates(n: int) -> String:
	_look(_policy.shipped(n))
	var usual := _read_from()
	_look(_policy.plan(n))
	var now := _read_from()
	if now < minf(usual, 25.0) - 0.01:
		return "gates read from %.2f m, shipped %.2f m" % [now, usual]
	if (usual - now) / _registry.battle.scroll_speed > 0.302:
		return "%.2f s less to react" % ((usual - now) / _registry.battle.scroll_speed)
	return ""


func _check_boss(n: int) -> String:
	var scene := _framing.scene
	for jolt: float in [0.0, -BattleCamera.SHAKE_METRES]:
		for z: float in [scene.boss_home_z, scene.boss_home_z * 0.5, scene.boss_near_z]:
			# The back edge of the head from afar, its front edge from close by.
			for edge: float in [-0.55, 0.55]:
				var head := Vector3(0.0, scene.boss_height, z + edge)
				_look(_policy.shipped(n), Vector2(0.0, jolt))
				var usual := _under_hud(head)
				_look(_policy.plan(n), Vector2(0.0, jolt))
				if _under_hud(head) < minf(usual, 0.0) - TOLERANCE:
					return "boss at %.1f, %.0f px under the HUD" % [z, _under_hud(head)]
	# Half way of a jump from home, 4.5 m up.
	var jumping := Vector3(0.0, scene.boss_height + 4.5, scene.boss_home_z * 0.5)
	_look(_policy.shipped(n))
	var before := _under_hud(jumping)
	_look(_policy.plan(n))
	if _under_hud(jumping) < minf(before, 0.0) - TOLERANCE:
		return "the jumping boss is %.0f px under the HUD" % -_under_hud(jumping)
	return ""


func _check_warnings(n: int) -> String:
	var half := _registry.battle.lane_width * 0.5
	var front := _framing.scene.boss_home_z + _framing.scene.boss_depth * 0.5
	_look(_policy.plan(n))
	for x: float in [-half, half]:
		for z: float in [front, front * 0.5, 0.0]:
			var ground := Vector3(x, 0.0, z)
			if _under_hud(ground) < 0.0:
				return "the ground at %s is under the HUD" % ground
			var at := _camera.unproject_position(ground).x
			if at < -TOLERANCE or at > 1080.0 + TOLERANCE:
				return "the ground at %s is off screen" % ground
	# The rear edge of the widest circle a jump warns: its landing is up to 0.5 m behind the front.
	var circle := Vector3(0.0, 0.0, _registry.bosses[0].jump_reach + 2.0)
	if _camera.unproject_position(circle).y > _framing.screen.y - _framing.safe_bottom + TOLERANCE:
		return "a jump's circle is cut off below"
	return ""


func _check_heels(n: int) -> String:
	_look(_policy.plan(n))
	var heel := Vector3(0.0, 0.0, _framing.grid.depth(n) + CameraFraming.BODY_BEHIND)
	var over := _camera.unproject_position(heel).y - (_framing.screen.y - _framing.safe_bottom)
	return "heels %.0f px too low" % over if over > TOLERANCE else ""


func _check_walls(n: int) -> void:
	var grid := _framing.grid
	var battle := _registry.battle
	var radius := _framing.scene.soldier_radius
	var half := battle.lane_width * 0.5
	var extent := grid.half_width(n) * grid.spacing + radius
	var limit := maxf(half - extent * (1.0 - battle.squeeze_ratio), 0.0)
	_look(_policy.plan(n))
	var left := INF
	var right := -INF
	for side: float in [-limit, limit]:
		for slot in ArmyGrid.drawn_count(n):
			var x := clampf(side + grid.points[slot].x * grid.gap(n), radius - half, half - radius)
			var z := grid.shift(n) + grid.points[slot].y * grid.gap(n)
			for y: float in [0.0, FIGURE_TOP]:
				# The head is narrower than the elbows and the feet.
				var wide := FIGURE_HALF if y == 0.0 else 0.17
				left = minf(left, _camera.unproject_position(Vector3(x - wide, y, z)).x)
				right = maxf(right, _camera.unproject_position(Vector3(x + wide, y, z)).x)
	var what := "%d soldiers, %s, %s" % [n, _framing.screen, _policy.name()]
	assert_gte(left, -TOLERANCE, what)
	assert_lte(right, 1080.0 + TOLERANCE, what)
