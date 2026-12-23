extends GutTest
## The game's soldier files (P4-A6.1): complete, within budget, free of prototypes/, and still what
## tools/art/bake_soldiers.sh makes of the approved art source.

const LODS := {"standard": SoldierModel.STANDARD, "lite": SoldierModel.LITE}
const MAPS: Array[String] = ["base", "normal", "orm"]
const Bake := preload("res://tools/art/bake_soldiers.gd")


func test_both_levels_are_complete() -> void:
	for lod: String in LODS:
		var model := load(LODS[lod]) as SoldierModel
		assert_not_null(model, lod)
		assert_eq(model.clip_row.size(), SoldierModel.Clip.size())
		var rows := model.clip_row[-1] + model.clip_frames[-1] + 1
		assert_eq(model.bones.get_height(), rows, "a texture row per frame")
		assert_eq(model.bones.get_width(), model.hide_column + 1)
		assert_eq(model.muzzles.size(), rows)
		for map in MAPS:
			assert_eq((model.get(map + "_map") as Texture2D).get_width(), 1024, lod + " " + map)
		assert_eq(model.mesh.get_surface_count(), 1, "one material, one draw call")
	var standard := load(SoldierModel.STANDARD) as SoldierModel
	var lite := load(SoldierModel.LITE) as SoldierModel
	assert_between(standard.triangles, 2000, 3000)
	assert_between(lite.triangles, 1000, 1500)
	assert_eq(lite.clip_row, standard.clip_row, "a change of quality goes on in the same frame")


func test_loops_close_and_running_keeps_its_step_when_the_guns_go_up() -> void:
	var model := load(SoldierModel.STANDARD) as SoldierModel
	const CLIP := SoldierModel.Clip
	for clip: int in [CLIP.IDLE, CLIP.RUN, CLIP.AIM, CLIP.RUN_AIM, CLIP.RUN_AIM_KICK]:
		var first := model.clip_row[clip]
		var last := first + model.clip_frames[clip]
		assert_lt(model.muzzles[first].distance_to(model.muzzles[last]), 0.004, "clip %d" % clip)
	assert_eq(model.clip_frames[CLIP.RUN], model.clip_frames[CLIP.RUN_AIM])
	assert_eq(model.clip_frames[CLIP.RUN_AIM], model.clip_frames[CLIP.RUN_AIM_KICK])
	assert_eq(model.clip_frames[CLIP.AIM], model.clip_frames[CLIP.AIM_KICK])


func test_the_files_are_what_the_art_source_bakes_to() -> void:
	for lod: String in LODS:
		var model := load(LODS[lod]) as SoldierModel
		var source := Bake.SOURCE % lod
		var again := "run tools/art/bake_soldiers.sh after changing the art source"
		assert_eq(model.source_sha, FileAccess.get_sha256(source), again)
		for map in MAPS:
			var ours := Bake.OUT + "textures/soldier_%s_%s.png" % [lod, map]
			var theirs := source.trim_suffix(".glb") + "_%s.png" % map
			assert_eq(FileAccess.get_sha256(ours), FileAccess.get_sha256(theirs), again)
	var bank := Bake.Bank.new()
	bank.setup(Bake.SOURCE % "lite")
	var made := Bake.make(bank)
	var model := load(SoldierModel.LITE) as SoldierModel
	assert_eq(made.muzzles, model.muzzles)
	assert_eq(made.clip_row, model.clip_row)
	assert_true(made.bones.get_image().get_data() == model.bones.get_image().get_data())
	assert_true(made.mesh.surface_get_arrays(0) == model.mesh.surface_get_arrays(0))


func test_nothing_the_game_loads_reaches_into_prototypes() -> void:
	var todo: Array[String] = ["res://scenes/main.tscn", "res://scenes/battle.tscn"]
	todo.append_array(LODS.values())
	var seen := {}
	while not todo.is_empty():
		var path: String = todo.pop_back()
		if seen.has(path):
			continue
		seen[path] = true
		assert_false(path.begins_with("res://prototypes/"), path)
		assert_false(path.begins_with("res://tools/"), path)
		for entry in ResourceLoader.get_dependencies(path):
			todo.append(entry.get_slice("::", entry.get_slice_count("::") - 1))
	assert_gt(seen.size(), 10, "the walk found the game's files")
	for file in _scripts("res://src"):
		var text := FileAccess.get_file_as_string(file)
		assert_false("res://prototypes" in text or "res://tools" in text, file)


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(sub)))
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
	return out
