extends GutTest
## BattleCamera with the framings of P4-A6.1: which one a screen gets and when it is chosen anew,
## how the camera eases while the army grows, and what a shake may do.

const HUD := 290.0
const FRAME := 1.0 / 60.0
const LONG := Vector2(1080.0, 2316.0)
const SHORT := Vector2(1080.0, 1440.0)

var _scene: CameraFraming.Scene
var _grid: ArmyGrid
var _view: SubViewport
var _camera: BattleCamera


func before_all() -> void:
	_scene = CameraFraming.Scene.from_registry(DataRegistry.load_dir())
	_grid = ArmyGrid.new(_scene.spacing)


func before_each() -> void:
	_view = SubViewport.new()
	_camera = BattleCamera.new()
	_view.add_child(_camera)
	add_child_autofree(_view)
	_camera.configure(_scene)


func test_works_before_it_is_configured() -> void:
	var bare := BattleCamera.new()
	add_child_autofree(bare)
	bare.follow(300, Vector2(3.8, 7.3), FRAME)
	bare.shake(1.0)
	bare.follow(300, Vector2(3.8, 7.3), FRAME)
	bare.reset()
	assert_true(bare.transform.is_finite())
	assert_eq(bare.framing_name(), "original")
	assert_eq(bare.framing_pitch(), 32.0)


func test_the_battle_scene_has_the_field_of_view_the_framings_are_made_for() -> void:
	var state := (load("res://scenes/battle.tscn") as PackedScene).get_state()
	var found := {}
	for node in state.get_node_count():
		if state.get_node_name(node) == &"Camera3D":
			for k in state.get_node_property_count(node):
				found[state.get_node_property_name(node, k)] = state.get_node_property_value(
					node, k
				)
	assert_almost_eq(float(found[&"fov"]), CameraFraming.FOV, 0.001)
	assert_eq(int(found[&"keep_aspect"]), Camera3D.KEEP_WIDTH)


func test_the_screen_decides_and_only_a_change_decides_again() -> void:
	_set_screen(LONG, 90.0, 48.0)
	assert_eq(_camera.framing_name(), "C4")
	assert_eq(_camera.framing_pitch(), 38.0)
	_settle(300)
	var stood := _camera.transform
	_set_screen(LONG, 90.0, 48.0)
	_camera.follow(1, Vector2.ZERO, FRAME)
	assert_lt(_camera.position.distance_to(stood.origin), 1.0, "the same screen eases on")
	_set_screen(SHORT, 0.0, 0.0)
	assert_eq(_camera.framing_name(), "C4 pulled back")
	assert_eq(_camera.framing_pitch(), 32.0)
	_camera.follow(100, _extent(100), FRAME)
	var there := _camera.transform
	_settle(100)
	assert_true(_camera.transform.is_equal_approx(there), "another screen starts settled")


func test_original_is_the_shipped_camera() -> void:
	_set_screen(LONG, 90.0, 48.0)
	_camera.set_original(true)
	assert_eq(_camera.framing_name(), "original")
	for extent: Vector2 in [Vector2(0.2, 0.0), Vector2(4.3, 7.275)]:
		for k in 600:
			_camera.follow(300, extent, FRAME)
		var pull := _camera.pull_for(extent.y, extent.x, LONG)
		var shipped := _camera.rest_for(LONG).translated_local(Vector3(0.0, 0.0, pull))
		assert_lt(_camera.position.distance_to(shipped.origin), 0.001)
		assert_almost_eq(_tilt(), 32.0, 0.001)
	_camera.set_original(false)
	_camera.follow(300, _extent(300), FRAME)
	assert_almost_eq(_tilt(), 38.0, 0.001)


func test_growing_from_1_to_300_eases_without_a_jump() -> void:
	for screen: Vector2 in [LONG, SHORT]:
		_set_screen(screen, 0.0, 0.0)
		_settle(1)
		var tilt := _tilt()
		var first := _drag_scale()
		var scales := PackedFloat32Array([first])
		for k in 240:
			_camera.follow(300, _extent(300), FRAME)
			scales.append(_drag_scale())
			assert_almost_eq(_tilt(), tilt, 0.0001, "the pitch stands still")
		var whole := scales[-1] - first
		assert_gt(whole, 0.0, "further away a pixel reaches further")
		for k in range(1, scales.size()):
			var step := scales[k] - scales[k - 1]
			assert_gte(step, -1e-6, "never back")
			assert_lt(step, whole * 0.1, "no jump in frame %d" % k)


func test_an_army_growing_one_by_one_moves_the_camera_gently() -> void:
	_set_screen(LONG, 90.0, 48.0)
	_settle(1)
	var last := _drag_scale()
	for n in range(1, 301):
		for k in 4:
			_camera.follow(n, _extent(n), FRAME)
			var now := _drag_scale()
			assert_lt(absf(now / last - 1.0), 0.01, "%d soldiers" % n)
			last = now


func test_a_formation_reaching_further_than_settled_is_kept_in_view() -> void:
	for screen: Vector2 in [LONG, SHORT]:
		_set_screen(screen, 90.0, 48.0)
		for n: int in [1, 30, 100]:
			var far := Vector2(4.3, _grid.depth(n) + 3.0)
			for k in 600:
				_camera.follow(n, far, FRAME)
			for x: float in [-far.x, far.x]:
				var heel := Vector3(x + signf(x) * 0.23, 0.0, far.y + 0.3)
				var at := _camera.unproject_position(heel)
				assert_between(at.x, 0.0, screen.x, "%d on %s" % [n, screen])
				assert_lt(at.y, screen.y - 48.0 + 0.5, "%d on %s" % [n, screen])
			for k in 600:
				_camera.follow(n, _extent(n), FRAME)
			var settled := _camera.position
			_camera.reset()
			_settle(n)
			assert_lt(_camera.position.distance_to(settled), 0.001, "and it comes back")


func test_a_shake_leaves_the_drag_scale_alone() -> void:
	for original: bool in [true, false]:
		_set_screen(LONG, 0.0, 0.0)
		_camera.set_original(original)
		_settle(100)
		var still := _drag_scale()
		var stood := _camera.position
		var moved := 0.0
		for k in 60:
			_camera.shake(1.0)
			_camera.follow(100, _extent(100), FRAME)
			moved = maxf(moved, _camera.position.distance_to(stood))
			assert_almost_eq(_drag_scale() / still, 1.0, 0.00001)
		assert_gt(moved, 0.2, "it did shake")
		_settle(100)


func test_the_strongest_shake_cuts_nobody_off() -> void:
	for screen: Vector2 in [LONG, SHORT]:
		_set_screen(screen, 120.0, 60.0)
		for n: int in [1, 10, 30, 61, 100, 300]:
			# Pressed against a wall, the furthest figure stands at the lane's very edge.
			var extent := Vector2(4.3, _grid.depth(n))
			_settle(n, extent)
			var widest := 0.0
			var lowest := 0.0
			var edge := 0.0
			for k in 200:
				_camera.shake(1.0)
				_camera.follow(n, extent, FRAME)
				for side: float in [-1.0, 1.0]:
					var body := _camera.unproject_position(Vector3(side * 4.53, 0.0, _side_z(n)))
					widest = maxf(widest, absf(body.x - 540.0))
					var lane := _camera.unproject_position(Vector3(side * 4.5, 0.0, 0.0))
					edge = maxf(edge, absf(lane.x - 540.0))
				lowest = maxf(
					lowest, _camera.unproject_position(Vector3(0.0, 0.0, extent.y + 0.3)).y
				)
			var what := "%d soldiers on %s" % [n, screen]
			assert_lt(widest, 540.5, "sides, " + what)
			assert_lt(edge, 540.5, "the lane's edge, " + what)
			assert_lt(lowest, screen.y - 60.0 + 0.5, "bottom, " + what)


func test_reset_goes_back_to_a_single_soldier() -> void:
	_set_screen(LONG, 0.0, 0.0)
	_settle(1, Vector2.ZERO)
	var one := _camera.position
	_settle(300)
	_camera.shake(1.0)
	_camera.reset()
	assert_lt(_camera.position.distance_to(one), 0.001)
	_camera.follow(1, Vector2.ZERO, FRAME)
	assert_lt(_camera.position.distance_to(one), 0.001, "the shake is over too")


func _set_screen(size: Vector2, safe_top: float, safe_bottom: float) -> void:
	_view.size = Vector2i(size)
	_camera.set_screen(size, safe_top, safe_bottom, HUD)


func _settle(n: int, extent := Vector2(-1.0, 0.0)) -> void:
	for k in 600:
		_camera.follow(n, _extent(n) if extent.x < 0.0 else extent, FRAME)


## The settled army in the middle of the lane.
func _extent(n: int) -> Vector2:
	var half := _grid.half_width(ArmyGrid.drawn_count(n)) * _grid.gap(n)
	return Vector2(half, _grid.depth(n))


## How far back the rearmost figure stands that touches the wall when the army is pressed to it.
func _side_z(n: int) -> float:
	var radius := _scene.soldier_radius
	var reach := _grid.half_width(n) * _grid.spacing + radius
	var limit := maxf(_scene.lane_width * 0.5 - reach * (1.0 - _scene.squeeze_ratio), 0.0)
	var out := 0.0
	for slot in ArmyGrid.drawn_count(n):
		if limit + absf(_grid.points[slot].x) * _grid.gap(n) >= 4.3 - 0.001:
			out = maxf(out, _grid.shift(n) + _grid.points[slot].y * _grid.gap(n))
	return out


func _tilt() -> float:
	return -rad_to_deg(_camera.basis.get_euler().x)


## BattleView.drag_scale(): metres of lane a pixel covers at the squad.
func _drag_scale() -> float:
	var depth := -(_camera.global_transform.affine_inverse() * Vector3.ZERO).z
	var y := _camera.unproject_position(Vector3.ZERO).y
	var width := float(_view.size.x)
	var left := _camera.project_position(Vector2(0.0, y), depth)
	var right := _camera.project_position(Vector2(width, y), depth)
	return (right.x - left.x) / width
