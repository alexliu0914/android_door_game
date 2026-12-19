extends GutTest
## The P4-A6.0 preview stage: army sizes, the game's formation, stable per-soldier animation and
## its isolation from the game's APK.

const PREVIEW := preload("res://prototypes/infantry/infantry_preview.tscn")
const Stage := preload("res://prototypes/infantry/infantry_stage.gd")

var _stage: Stage


func before_each() -> void:
	var preview := PREVIEW.instantiate()
	add_child_autofree(preview)
	_stage = preview.call("stage")
	await wait_process_frames(2)


func test_draws_every_army_size_up_to_the_field_cap() -> void:
	var infantry: MultiMeshInstance3D = _stage.get_node("Infantry")
	for n: int in [1, 30, 150, 300]:
		_stage.set_count(n)
		await wait_process_frames(2)
		assert_eq(_stage.soldier_count(), n)
		assert_eq(infantry.multimesh.visible_instance_count, n)
	_stage.set_count(5000)
	await wait_process_frames(2)
	assert_eq(_stage.soldier_count(), SoldierStore.CAPACITY, "never past the instance buffer")
	assert_eq(infantry.multimesh.visible_instance_count, SoldierStore.CAPACITY)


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


func test_switching_quality_does_not_pile_up_resources() -> void:
	for i in 3:
		_stage.set_quality(i)
	await wait_process_frames(2)
	var before := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	for i in 60:
		_stage.set_quality(i % 3)
		_stage.model = (i % 2) as Stage.Model
	await wait_process_frames(2)
	assert_eq(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), before)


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
