extends GutTest
## Ordinary enemies must be seen as early with the P4-A6.1 camera as with the shipped one: on every
## screen and at every army size, at most 0.3 s of reaction time may go. Every place on screen is
## asked of a real Camera3D, not of the maths that made the choice.

const HUDS: PackedFloat32Array = [330.0, 290.0]
const HEIGHTS: PackedInt32Array = [2400, 2316, 1920, 1620, 1440]
const SAFE_AREAS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(80.0, 0.0), Vector2(90.0, 48.0), Vector2(120.0, 60.0)
]
const MOST_LOST_SECONDS := 0.3
const SEARCH_STEPS := 14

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


func test_the_scene_knows_the_enemies() -> void:
	# grunt: 3 m/s of its own and 5 m/s of road; waves are up to 8 m deep behind z = -40.
	assert_almost_eq(_framing.scene.enemy_speed, 8.0, 0.0001)
	assert_almost_eq(_framing.scene.enemy_spawn_z, -48.0, 0.0001)


func test_enemies_are_seen_as_early_as_with_the_shipped_camera() -> void:
	for hud in HUDS:
		for height in HEIGHTS:
			for safe in SAFE_AREAS:
				_choose(height, safe, hud)
				var worst := 0.0
				var at := 0
				for n in range(1, ArmyGrid.CAPACITY + 1):
					var lost := (
						(_seen_from(_policy.shipped(n)) - _seen_from(_policy.plan(n)))
						/ _framing.scene.enemy_speed
					)
					if lost > worst:
						worst = lost
						at = n
				assert_lte(
					worst,
					MOST_LOST_SECONDS,
					(
						"%d high, %s, HUD %.0f, %s: %.2f s at %d soldiers"
						% [height, safe, hud, _policy.name(), worst, at]
					)
				)


## On the phones the game is played on nothing hides an enemy at all.
func test_on_tall_screens_enemies_are_seen_from_where_they_appear() -> void:
	for height: int in [2400, 2316, 1920]:
		for safe in SAFE_AREAS:
			_choose(height, safe, HUDS[0])
			for n: int in [1, 10, 30, 100, 300]:
				assert_eq(_seen_from(_policy.plan(n)), 48.0, "%d, %s, %d" % [height, safe, n])


## An enemy that walks along the lane's edge stays in the picture until it touches the front row.
func test_enemies_at_the_edge_of_the_lane_never_leave_the_picture() -> void:
	var half := _registry.battle.lane_width * 0.5
	for height in HEIGHTS:
		for safe in SAFE_AREAS:
			_choose(height, safe, HUDS[0])
			for n: int in [1, 10, 30, 100, 300]:
				_camera.transform = _policy.plan(n).transform()
				for z: float in [-48.0, -18.0, -5.0, 0.0]:
					for side: float in [-half, half]:
						var x := _camera.unproject_position(Vector3(side, 0.0, z)).x
						assert_between(
							x, 0.0, 1080.0, "%d high, %d soldiers, %.0f m" % [height, n, z]
						)


## The report tool's formula and the real camera agree.
func test_the_formula_agrees_with_the_camera() -> void:
	_choose(1440, SAFE_AREAS[1], HUDS[0])
	for n: int in [1, 30, 138, 300]:
		for plan: CameraFraming.Plan in [_policy.shipped(n), _policy.plan(n)]:
			var road := _framing.readable_road(plan, 0.0, _framing.scene.enemy_height, 48.0)
			assert_almost_eq(road, _seen_from(plan), 0.02)


func _choose(height: int, safe: Vector2, hud: float) -> void:
	_view.size = Vector2i(1080, height)
	_framing.set_screen(Vector2(1080.0, height), safe.x, safe.y, hud)
	_policy = CameraPolicy.new(_framing)


## Metres ahead from which a whole enemy stands below the HUD, found by walking up the road.
func _seen_from(plan: CameraFraming.Plan) -> float:
	_camera.transform = plan.transform()
	var near := 0.0
	var far := -_framing.scene.enemy_spawn_z
	if _is_seen(far):
		return far
	for k in SEARCH_STEPS:
		var middle := (near + far) * 0.5
		if _is_seen(middle):
			near = middle
		else:
			far = middle
	return near


func _is_seen(away: float) -> bool:
	var top := _camera.unproject_position(Vector3(0.0, BattleView.ENEMY_HEIGHT, -away))
	return top.y >= _framing.safe_top + _framing.hud_height
