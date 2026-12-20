extends GutTest
## The P4-A6.0 preview stage: army sizes, the game's formation, stable per-soldier animation,
## R1 / R2 switching, scale, lighting and its isolation from the game's APK.

const PREVIEW := preload("res://prototypes/infantry/infantry_preview.tscn")
const Stage := preload("res://prototypes/infantry/infantry_stage.gd")
const InfantryRenderer := preload("res://prototypes/infantry/infantry_renderer.gd")
const SCALES: Array[float] = [1.0, 0.9, 0.85, 0.8]

var _preview: Node
var _stage: Stage
var _r1: InfantryRenderer
var _r2: InfantryRenderer


func before_each() -> void:
	_preview = PREVIEW.instantiate()
	add_child_autofree(_preview)
	_stage = _preview.call("stage")
	_r1 = _stage.get_node("InfantryR1")
	_r2 = _stage.get_node("InfantryR2")
	await wait_process_frames(2)


func test_draws_every_army_size_up_to_the_field_cap() -> void:
	for n: int in [1, 10, 30, 100, 150, 300]:
		_stage.set_count(n)
		await wait_process_frames(2)
		assert_eq(_stage.soldier_count(), n)
		assert_eq(_r2.multimesh.visible_instance_count, n)
	_stage.set_count(5000)
	await wait_process_frames(2)
	assert_eq(_stage.soldier_count(), SoldierStore.CAPACITY, "never past the instance buffer")
	assert_eq(_r2.multimesh.visible_instance_count, SoldierStore.CAPACITY)


func test_army_stands_on_the_games_round_formation() -> void:
	var battle := DataRegistry.load_dir().battle
	var slots := Formation.hex_points(battle.formation_spacing, SoldierStore.CAPACITY)
	_stage.set_count(150)
	_stage.snap()
	await wait_process_frames(2)
	var front := INF
	for id in 150:
		front = minf(front, slots[id].y)
	var shown := _stage.snapshot()
	assert_eq(shown.size(), 150)
	for id in 150:
		var at: Vector3 = shown[id]
		assert_almost_eq(at.x, slots[id].x, 0.001)
		assert_almost_eq(at.y, slots[id].y - front, 0.001)


func test_losing_soldiers_does_not_move_or_rephase_the_others() -> void:
	_stage.set_count(300)
	_stage.anim = Stage.Anim.RUN
	_stage.snap()
	await wait_process_frames(2)
	# Frozen time, so the only change between the two snapshots is who is alive.
	_stage.set_process(false)
	var before := _stage.snapshot()
	_stage.remove_scattered(40)
	_stage._process(0.0)
	var after := _stage.snapshot()
	assert_eq(after.size(), 260)
	var moved := 0
	for id: int in after:
		if not (after[id] as Vector3).is_equal_approx(before[id]):
			moved += 1
	assert_eq(moved, 0, "survivors keep their place and step phase")


func test_army_does_not_step_in_unison() -> void:
	_stage.set_count(300)
	_stage.anim = Stage.Anim.RUN
	await wait_process_frames(3)
	var buckets := PackedInt32Array()
	buckets.resize(10)
	for at: Vector3 in _stage.snapshot().values():
		buckets[mini(int(at.z * 10.0), 9)] += 1
	for count in buckets:
		assert_between(count, 20, 40, "phases spread over the whole step cycle")


func test_instance_data_is_twenty_floats_with_a_white_colour() -> void:
	_stage.set_count(300)
	_stage.model_scale = 0.85
	await wait_process_frames(2)
	assert_true(_r2.multimesh.use_colors, "vertex colours need instance colours switched on")
	assert_true(_r2.multimesh.use_custom_data)
	var buffer := _r2.buffer()
	assert_eq(buffer.size(), SoldierStore.CAPACITY * InfantryRenderer.STRIDE)
	var bad := 0
	for i in 300:
		var o := i * InfantryRenderer.STRIDE
		for c in 4:
			if buffer[o + InfantryRenderer.COLOR_AT + c] != 1.0:
				bad += 1
		# Flash, phase, run and recoil all stay in 0..1.
		for c in 4:
			var value := buffer[o + InfantryRenderer.CUSTOM_AT + c]
			if value < 0.0 or value > 1.0:
				bad += 1
	assert_eq(bad, 0)


func test_scaled_soldiers_keep_their_feet_on_the_ground_and_their_slot() -> void:
	_stage.set_count(100)
	_stage.snap()
	for scale in SCALES:
		_stage.model_scale = scale
		await wait_process_frames(2)
		var buffer := _r2.buffer()
		var shown := _stage.snapshot()
		var floor_y := _stage.current_mesh().get_aabb().position.y
		for i in 100:
			var o := i * InfantryRenderer.STRIDE
			assert_almost_eq(buffer[o], scale, 0.0001)
			assert_almost_eq(buffer[o + 5], scale, 0.0001)
			# The transform scales about the origin, where the model's feet are.
			assert_almost_eq(buffer[o + 7] + floor_y * scale, 0.0, 0.0001, "feet on y = 0")
		# Scaling never moves a soldier: positions are the formation's at every scale.
		var first: Vector3 = shown[0]
		assert_almost_eq(_r2.buffer()[3], first.x, 0.0001)
		assert_almost_eq(_r2.buffer()[11], first.y, 0.0001)


func test_switches_between_r2_r1_and_the_block() -> void:
	_stage.set_count(30)
	var shown := [_r2, _r1, _stage.get_node("OldSoldiers")]
	for model: int in [Stage.Model.R1, Stage.Model.BLOCK, Stage.Model.R2]:
		_stage.model = model as Stage.Model
		await wait_process_frames(2)
		for i in shown.size():
			assert_eq((shown[i] as Node3D).visible, i == model, "only the chosen model is drawn")
		var current: MultiMeshInstance3D = shown[model]
		assert_eq(current.multimesh.visible_instance_count, 30)
		assert_eq(current.multimesh.mesh, _stage.current_mesh())
	var models := _stage.models()
	_stage.set_quality(0)
	assert_eq(_stage.current_mesh(), models.r2["lite"])
	_stage.set_quality(2)
	assert_eq(_stage.current_mesh(), models.r2["standard"], "R2 has no High")
	_stage.narrow_stripe = true
	assert_eq(_stage.current_mesh(), models.r2["standard_narrow"])
	_stage.model = Stage.Model.R1
	assert_eq(_stage.current_mesh(), models.r1[2])


func test_lighting_changes_only_the_r2_material() -> void:
	var plain: ShaderMaterial = _r2.material_override
	_stage.set_lighting(Stage.Lighting.B)
	var soft: ShaderMaterial = _r2.material_override
	assert_ne(soft, plain, "B uses the soft shader")
	assert_false(_stage.shadow)
	assert_eq(soft.get_shader_parameter("ao_strength"), 0.0)
	_stage.set_lighting(Stage.Lighting.C)
	assert_eq(_r2.material_override, soft)
	assert_true(_stage.shadow, "C brings the contact shadows")
	assert_eq(soft.get_shader_parameter("ao_strength"), 1.0)
	assert_eq(soft.get_shader_parameter("gloss_strength"), 1.0)
	_stage.set_lighting(Stage.Lighting.A)
	assert_eq(_r2.material_override, plain)
	assert_false(_stage.shadow)


func test_animation_switch_reaches_every_material() -> void:
	_stage.set_animated(false)
	for renderer: InfantryRenderer in [_r1, _r2]:
		for index in 2:
			if renderer == _r1 and index == 1:
				continue
			renderer.use_material(index)
			var material: ShaderMaterial = renderer.material_override
			assert_eq(material.get_shader_parameter("animate"), false)


func test_pose_follows_the_action_or_is_held() -> void:
	var material: ShaderMaterial = _r2.material_override
	_stage.anim = Stage.Anim.RUN
	_stage.snap()
	await wait_process_frames(2)
	assert_almost_eq(
		float(material.get_shader_parameter("aim")), 0.0, 0.001, "carries when running"
	)
	_stage.anim = Stage.Anim.RUN_SHOOT
	_stage.snap()
	await wait_process_frames(2)
	assert_almost_eq(float(material.get_shader_parameter("aim")), 1.0, 0.001, "aims when shooting")
	_stage.pose = 0.0
	_stage.snap()
	await wait_process_frames(2)
	assert_almost_eq(float(material.get_shader_parameter("aim")), 0.0, 0.001, "held pose")


func test_whole_army_shares_one_box_that_holds_every_animated_soldier() -> void:
	var battle := DataRegistry.load_dir().battle
	var bounds := InfantryRenderer.BOUNDS
	for node: MultiMeshInstance3D in [_r1, _r2, _stage.get_node("ContactShadows")]:
		assert_eq(
			node.custom_aabb, bounds, "%s is culled as a whole, never per soldier" % node.name
		)
	# The furthest a vertex can be from its slot: the model's own reach plus lean, recoil, twist.
	var reach := 0.0
	for mesh: Mesh in [_stage.models().r1[2], _stage.models().r2["standard"]]:
		var box := mesh.get_aabb()
		reach = maxf(reach, box.position.length())
		reach = maxf(reach, box.end.length())
	reach += 0.3
	var slots := Formation.hex_points(battle.formation_spacing, SoldierStore.CAPACITY)
	var depth := 0.0
	for slot in slots:
		depth = maxf(depth, absf(slot.y))
	var side := battle.lane_width * 0.5 + Stage.SWAY_METRES + reach
	assert_lt(side, bounds.end.x)
	assert_gt(-side, bounds.position.x)
	assert_lt(2.0 * depth + reach, bounds.end.z)
	assert_lt(reach, bounds.end.y)


func test_switching_does_not_pile_up_resources() -> void:
	for i in 3:
		_stage.set_quality(i)
		_stage.model = i as Stage.Model
		_stage.set_lighting(i)
		await wait_process_frames(1)
	_stage.narrow_stripe = true
	await wait_process_frames(2)
	var before := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	for i in 60:
		_stage.set_quality(i % 3)
		_stage.model = (i % 3) as Stage.Model
		_stage.set_lighting(i % 3)
		_stage.narrow_stripe = i % 2 == 0
		_stage.model_scale = SCALES[i % 4]
		await wait_process_frames(1)
	assert_eq(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), before)


func test_one_touch_hides_the_whole_interface_and_a_touch_brings_it_back() -> void:
	assert_true(_preview.call("ui_visible"))
	_preview.call("set_ui_visible", false)
	assert_false(_preview.call("ui_visible"))
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	_preview.call("_input", touch)
	assert_true(_preview.call("ui_visible"))


func test_game_export_leaves_the_prototype_out() -> void:
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	var checked := 0
	for section in presets.get_sections():
		if section.ends_with(".options"):
			continue
		var excluded: String = presets.get_value(section, "exclude_filter", "")
		assert_string_contains(excluded, "prototypes/*", presets.get_value(section, "name"))
		checked += 1
	assert_eq(checked, 2, "debug and release")
	var main: String = ProjectSettings.get_setting("application/run/main_scene")
	assert_eq(main, "res://scenes/main.tscn", "the game still starts in the game")
