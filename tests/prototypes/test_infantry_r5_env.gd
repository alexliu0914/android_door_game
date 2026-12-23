extends GutTest
## The two environments of the R5-3 preview (P4-A6.0-R5-3): one set of calls, a road that rolls at
## the game's speed and repeats without a seam, warnings in the game's shape, bullets within the
## game's limits, and an island light enough for a phone.

const Base := preload("res://prototypes/infantry/r5/r5_lane_base.gd")
const GameLane := preload("res://prototypes/infantry/r5/r5_lane.gd")
const IslandLane := preload("res://prototypes/infantry/r5/r5_island.gd")
const IslandAssets := preload("res://prototypes/infantry/r5/r5_island_assets.gd")
const SHADER_DIR := "res://prototypes/infantry/r5/shaders/"
const FRAME := 1.0 / 60.0

var _registry: DataRegistry
var _lanes: Array[Base] = []


func before_each() -> void:
	_registry = DataRegistry.load_dir()
	_lanes = [GameLane.new(), IslandLane.new()]
	for lane in _lanes:
		add_child_autofree(lane)
		lane.setup(_registry.battle, _registry)


func test_road_rolls_at_the_games_speed_and_stops_when_paused() -> void:
	for lane in _lanes:
		for i in 120:
			lane.advance(FRAME)
		assert_almost_eq(lane.scroll, _registry.battle.scroll_speed * 2.0, 0.001)
		lane.running = false
		var stopped := lane.scroll
		lane.advance(1.0)
		assert_eq(lane.scroll, stopped)


func test_island_land_always_reaches_from_behind_the_army_to_the_headland() -> void:
	var island := _lanes[1]
	var length := IslandAssets.new().length
	for k in 200:
		island.set_scroll(k * 0.73)
		var starts: Array[float] = []
		for i in IslandLane.SEGMENTS:
			starts.append((island.get_node("Land%d" % i) as Node3D).position.z)
		assert_gte(starts[0], 20.0, "land behind the army")
		assert_lte(starts[-1] - length, -107.0, "land behind the headland")
		for i in range(1, starts.size()):
			assert_almost_eq(starts[i - 1] - starts[i], length, 0.001)


func test_island_repeats_after_one_length() -> void:
	var island := _lanes[1]
	var length := IslandAssets.new().length
	# Walls, dashes and slabs of the road shader all fit a whole number of times.
	for part: float in [7.2, 3.6, 14.4]:
		assert_almost_eq(fposmod(length / part + 0.5, 1.0), 0.5, 0.0001)
	island.set_scroll(5.0)
	var before := (island.get_node("Land0") as Node3D).position
	island.set_scroll(5.0 + length)
	assert_almost_eq((island.get_node("Land0") as Node3D).position, before, Vector3.ONE * 0.001)


func test_both_answer_the_same_calls_and_clear_takes_everything_away() -> void:
	for lane in _lanes:
		var pose := lane.boss_pose(Base.Warnings.Act.WALK, 0.0, 1.0)
		lane.show_gate(-17.0, 25.0, -10.0)
		lane.show_gate(-37.0, 2.0, -2.0, 1, GateEffect.Kind.MULTIPLY, GateEffect.Kind.DIVIDE)
		lane.show_enemies(PackedFloat32Array([-1.0, 1.0]), PackedFloat32Array([-20.0, -21.0]))
		lane.show_boss(Vector3(1.0, 0.0, -9.5), pose)
		lane.warn_charge(1.0, 3.0, 0.5)
		lane.warn_circle(0.0, 0.5, 1.8, 0.5)
		lane.bullets.fire(Vector3(0.0, 0.5, -0.5))
		lane.advance(FRAME)
		assert_eq(lane.props.enemy_count, 2)
		assert_true(lane.warnings.strip.visible)
		assert_true(lane.warnings.marks.circle.visible)
		assert_eq(lane.bullets.drawn(), 1)
		lane.clear()
		lane.advance(FRAME)
		assert_eq(lane.props.enemy_count, 0)
		assert_false(lane.warnings.strip.visible)
		assert_false(lane.warnings.marks.circle.visible)
		assert_false(lane.warnings.marks.shadow.visible)
		assert_eq(lane.bullets.drawn(), 0)
		for label: Label3D in lane.props.find_children("*", "Label3D", true, false):
			assert_false(label.is_visible_in_tree())


func test_gates_say_what_the_game_says() -> void:
	for lane in _lanes:
		lane.show_gate(-17.0, 25.0, -10.0)
		var texts: Array[String] = []
		for label: Label3D in lane.props.find_children("*", "Label3D", true, false):
			if label.is_visible_in_tree():
				texts.append(label.text)
		assert_has(texts, "+25")
		assert_has(texts, TextFormat.signed_count(-10.0))


func test_a_gates_lamps_have_its_own_colour() -> void:
	var lane := _lanes[1]
	var gate: Object = lane.props._gates[0]
	for values: Array in [[-20.0, 40.0], [40.0, -20.0]]:
		lane.show_gate(-17.0, values[0], values[1])
		var frame := gate.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var posts := frame.material_override as ShaderMaterial
		for side in 2:
			var lamp: Color = posts.get_shader_parameter("lamp_" + ["left", "right"][side])
			assert_eq(lamp.g > lamp.r, values[side] > 0.0, "%s on side %d" % [values[side], side])


## Red on red said nothing: the island's boss is red all the time.
func test_the_islands_boss_glows_brightly_before_an_attack() -> void:
	var lane := _lanes[1]
	var act := Base.Warnings.Act
	var body: ShaderMaterial = lane.props._boss_material
	lane.show_boss(Vector3.ZERO, lane.boss_pose(act.IDLE))
	assert_eq((body.get_shader_parameter("shade") as Color).a, 0.0, "his own red at rest")
	var brightest := 0.0
	var dullest := 1.0
	for i in 60:
		lane.advance(FRAME)
		lane.show_boss(Vector3.ZERO, lane.boss_pose(act.CHARGE_WARN, 0.2 + i / 80.0))
		var glow: Color = body.get_shader_parameter("shade")
		assert_gte(glow.a, 0.45)
		assert_gt(glow.g, 0.45, "orange or lighter, never red")
		brightest = maxf(brightest, glow.g * glow.a)
		dullest = minf(dullest, glow.g * glow.a)
	assert_gt(brightest, dullest * 2.0, "and it pulses")


func test_only_the_active_environment_brings_sky_and_sun() -> void:
	_lanes[0].set_active(false)
	assert_null(_lanes[0].world_environment.environment)
	assert_false(_lanes[0].sun.visible)
	assert_not_null(_lanes[1].world_environment.environment)
	_lanes[0].set_active(true)
	assert_not_null(_lanes[0].world_environment.environment)
	assert_true(_lanes[0].is_visible_in_tree())


func test_charge_strip_has_the_games_shape() -> void:
	var boss := _registry.bosses[0]
	for lane in _lanes:
		lane.show_boss(Vector3(1.2, 0.0, boss.home_z), lane.boss_pose(Base.Warnings.Act.IDLE))
		lane.warn_charge(1.2, boss.strip_width[0], 0.4)
		var strip := lane.warnings.strip
		var front := boss.home_z + boss.depth * 0.5
		assert_almost_eq(strip.scale.x, boss.strip_width[0], 0.001)
		assert_almost_eq(strip.position.z - strip.scale.z * 0.5, front, 0.001)
		assert_almost_eq(
			strip.position.z + strip.scale.z * 0.5, BossView.STRIP_REAR_Z, 0.001, "past the army"
		)
		lane.strike_charge(1.2, boss.strip_width[0])
		assert_false(strip.visible, "the strike ends the warning")


func test_jump_circle_has_the_warned_radius_and_fills_up() -> void:
	var radius := _registry.bosses[0].jump_radius[0]
	for lane in _lanes:
		var marks := lane.warnings.marks
		lane.warn_circle(0.4, 0.5, radius, 0.25)
		assert_almost_eq(marks.circle.scale.x, radius, 0.001)
		assert_almost_eq(marks.fill.scale.x, radius * 0.25, 0.001)
		assert_almost_eq(marks.circle.position.x, 0.4, 0.001)
		assert_almost_eq(marks.circle.position.z, 0.5, 0.001)
		lane.warn_circle(0.4, 0.5, radius, 1.0)
		assert_almost_eq(marks.fill.scale.x, radius, 0.001, "full while the boss is in the air")


func test_boss_poses_are_the_games() -> void:
	var lane := _lanes[0]
	var act := Base.Warnings.Act
	assert_almost_eq(lane.boss_pose(act.CHARGE_WARN, 1.0).pitch, BossPose.CHARGE_LEAN, 0.001)
	assert_almost_eq(lane.boss_pose(act.JUMP_WARN, 1.0).squash, BossPose.JUMP_CROUCH, 0.001)
	assert_almost_eq(lane.boss_pose(act.JUMP, 0.5).lift, BossPose.JUMP_HEIGHT, 0.001)
	assert_almost_eq(lane.boss_pose(act.RECOVER, 1.0).squash, 0.0, 0.001)
	assert_eq(lane.boss_pose(act.IDLE).lift, 0.0)


func test_bullets_start_at_the_muzzle_and_keep_the_rifles_speed_and_range() -> void:
	var unit := _registry.units[_registry.battle.squad_unit]
	for lane in _lanes:
		var bullets := lane.bullets
		bullets.fire(Vector3(0.7, 0.52, -1.0))
		assert_eq(bullets.bullet_at(0), Vector3(0.7, 0.52, -1.0))
		bullets.advance(0.1)
		var at := bullets.bullet_at(0)
		assert_almost_eq(at.z, -1.0 - unit.projectile_speed * 0.1, 0.001)
		assert_almost_eq(at.x, 0.7, 0.001)
		bullets.advance(unit.attack_range / unit.projectile_speed)
		assert_eq(bullets.live, 0, "gone past the rifle's range")
		bullets.fire(Vector3.ZERO, 0.0, 0, 3.0)
		bullets.advance(3.1 / unit.projectile_speed)
		assert_eq(bullets.live, 0, "ends where the caller says")


func test_a_full_volley_stays_under_the_games_bullet_cap() -> void:
	for lane in _lanes:
		for frame in 60:
			for i in 40:
				lane.bullets.fire(Vector3(i * 0.2 - 4.0, 0.5, 0.0))
			lane.advance(FRAME)
			assert_lte(lane.bullets.drawn(), BattleView.BULLETS_SHOWN)
		assert_gt(lane.bullets.live, BattleView.BULLETS_SHOWN)
		assert_lte(lane.bullets.live, ProjectileStore.CAPACITY)


func test_same_calls_give_the_same_bullets_and_road() -> void:
	var runs: Array = []
	for run in 2:
		var lane := IslandLane.new()
		add_child_autofree(lane)
		lane.setup(_registry.battle, _registry)
		for frame in 45:
			if frame % 3 == 0:
				lane.bullets.fire(
					Vector3(frame * 0.1 - 2.0, 0.5, 0.0), 0.05 * (frame % 4), frame % 4
				)
			lane.advance(FRAME)
		var places: Array = [lane.scroll]
		for i in lane.bullets.live:
			places.append(lane.bullets.bullet_at(i))
		runs.append(places)
	assert_eq(runs[0], runs[1])


func test_island_is_light_enough() -> void:
	var assets := IslandAssets.new()
	var recorded: Dictionary = IslandAssets.read_stats()["meshes"]
	var triangles := {}
	for title in assets.meshes:
		var mesh := assets.meshes[title]
		assert_eq(mesh.get_surface_count(), 1, title)
		var index: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		triangles[title] = index.size() / 3
		assert_eq(triangles[title], int(recorded[title]["triangles"]), title)
	# The most that can stand in the tree at once: two near lengths and two far ones, a gate, the
	# boss and ten enemies.
	var land: int = 2 * triangles["SegNear"] + 2 * triangles["SegFar"] + triangles["Isles"]
	var props: int = triangles["Gate"] + triangles["Boss"] + 10 * triangles["Bot"]
	assert_lte(land + props, 60000)
	assert_eq(assets.shore.get_size(), Vector2(96.0, 128.0))
	assert_eq(assets.noise.get_size(), Vector2(128.0, 128.0))


func test_never_more_than_two_near_lengths() -> void:
	var island := _lanes[1]
	var near: Mesh = IslandAssets.new().meshes["SegNear"]
	for k in 90:
		island.set_scroll(k * 0.5)
		var count := 0
		for i in IslandLane.SEGMENTS:
			count += int((island.get_node("Land%d" % i) as MeshInstance3D).mesh == near)
		assert_between(count, 1, 2)


func test_shaders_read_no_screen_or_depth() -> void:
	var seen := 0
	for file in DirAccess.get_files_at(SHADER_DIR):
		if file.begins_with("env_") and file.ends_with(".gdshader"):
			seen += 1
			var code := FileAccess.get_file_as_string(SHADER_DIR + file)
			for hint: String in ["hint_screen_texture", "hint_depth_texture", "SCREEN_TEXTURE"]:
				assert_false(code.contains(hint), "%s uses %s" % [file, hint])
	assert_gte(seen, 7)
