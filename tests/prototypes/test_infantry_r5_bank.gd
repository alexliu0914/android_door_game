extends GutTest
## The R5 bone bank (P4-A6.0-R5-3): what the army's shader reads must be the pose that Godot's
## own Skeleton3D takes. A model built in code covers the logic; the final models are held to the
## same checks as soon as they exist.

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const MODELS := "res://prototypes/infantry/r5/models/infantry_r5_%s.glb"
const LODS := {"lite": [700, 1300], "standard": [1500, 2600]}
const HEIGHT := 0.874
const TEXTURE_SIZE := 1024
const CHECKED: Array = [
	["Idle", 0],
	["Idle", 17],
	["Run", 4],
	["Run", 15],
	["RunShoot", 21],
	["Hit", 8],
	["Defeat", 24],
	["AimKick", 33],
	["RunAimKick", 9],
]

var _bank: Bank
var _scene: Node3D


func before_all() -> void:
	_scene = Fixture.scene()
	add_child(_scene)
	_bank = Bank.new()
	_bank.build(_scene)


func after_all() -> void:
	_scene.free()


func _built(scene: Node3D) -> Bank:
	var bank := Bank.new()
	bank.build(scene)
	scene.free()
	return bank


func _problems_with(bank: Bank, text: String) -> int:
	var count := 0
	for problem in bank.problems:
		count += 1 if problem.contains(text) else 0
	return count


## The matrix of a texture column as the shader reads it.
func _matrix(bank: Bank, column: int, row: int) -> Transform3D:
	var texels: Array[Color] = []
	for i in 3:
		texels.append(bank.image.get_pixel(column * 3 + i, row))
	return Transform3D(
		Vector3(texels[0].r, texels[1].r, texels[2].r),
		Vector3(texels[0].g, texels[1].g, texels[2].g),
		Vector3(texels[0].b, texels[1].b, texels[2].b),
		Vector3(texels[0].a, texels[1].a, texels[2].a)
	)


## Largest distance between where the texture and the posed Skeleton3D put a point of each bone.
func _worst_gap(bank: Bank, scene: Node3D, clip: String, frame: int) -> float:
	var skeleton := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var instance := skeleton.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	skeleton.reset_bone_poses()
	player.play(clip)
	player.pause()
	player.seek(frame / Bank.FPS, true)
	var turn := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	var worst := 0.0
	for column in instance.skin.get_bind_count():
		var bone := instance.skin.get_bind_bone(column)
		if bone < 0:
			bone = skeleton.find_bone(instance.skin.get_bind_name(column))
		var pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
		var hidden := skeleton.get_bone_pose_scale(bone).x < 0.5
		var name := skeleton.get_bone_name(bone)
		assert_eq(bank.is_hidden(clip, frame, name), hidden, "%s %d %s" % [clip, frame, name])
		var rest := instance.skin.get_bind_pose(column).affine_inverse()
		var row: int = bank.clips[clip]["row"] + frame
		# A hidden hand has shrunk onto its joint, so there only the joint can be compared.
		var points := [Vector3.ZERO] if hidden else [Vector3(0.3, 0, 0), Vector3(0, 0.2, 0.3)]
		for point: Vector3 in points:
			var wanted := turn * pose * point
			worst = maxf(worst, (_matrix(bank, column, row) * rest * point).distance_to(wanted))
	return worst


func test_a_good_model_has_no_problems() -> void:
	assert_eq(_bank.problems, PackedStringArray())
	assert_true(_bank.is_ok())
	assert_eq(_bank.columns.size(), Bank.BONES.size())
	for bone in Bank.BONES:
		assert_true(_bank.columns.has(bone), bone)
	assert_eq(_bank.triangles, Bank.BONES.size())
	assert_not_null(_bank.base_color)


func test_every_clip_has_its_own_rows() -> void:
	var next := 0
	for clip: String in Bank.CLIPS:
		var info: Dictionary = _bank.clips[clip]
		assert_eq(info["row"], next, "%s starts where the last one ended" % clip)
		assert_eq(info["frames"], Fixture.FRAMES[clip], clip)
		assert_eq(info["loop"], Bank.CLIPS[clip], clip)
		next += info["frames"] + 1
	assert_eq(_bank.image.get_height(), next)
	assert_eq(_bank.image.get_width(), Bank.BONES.size() * 3 + 1)
	assert_eq(_bank.image.get_format(), Image.FORMAT_RGBAF)
	assert_eq(_bank.texture_bytes(), next * (Bank.BONES.size() * 3 + 1) * 16)


func test_matrices_are_the_pose_of_the_skeleton() -> void:
	for entry: Array in CHECKED:
		var gap := _worst_gap(_bank, _scene, entry[0], entry[1])
		assert_lt(gap, 0.0005, "%s frame %d" % entry)


func test_values_stay_in_range() -> void:
	var values := _bank.image.get_data().to_float32_array()
	var bad := 0
	for value in values:
		bad += 1 if not is_finite(value) or absf(value) > Bank.REACH else 0
	assert_eq(bad, 0)


func test_one_left_hand_shows_at_a_time() -> void:
	var last := _bank.image.get_width() - 1
	var packed: PackedByteArray = _bank.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	for clip: String in Bank.CLIPS:
		var aims := clip.contains("Aim") or clip.contains("Shoot")
		assert_eq(_bank.is_hidden(clip, 3, "fist_L"), aims, "%s fist" % clip)
		assert_eq(_bank.is_hidden(clip, 3, "palm_L"), not aims, "%s palm" % clip)
		var flags := _bank.image.get_pixel(last, _bank.clips[clip]["row"] + 3)
		for hand: String in ["palm_L", "fist_L"]:
			var vertex: int = _bank.columns[hand] * 3
			var group := packed[vertex * 4 + 3] - 1
			var shows := 0.0 if _bank.is_hidden(clip, 3, hand) else 1.0
			assert_eq(flags[group], shows, "%s flag of %s" % [clip, hand])
		assert_eq(flags.b + flags.a, 0.0, "%s unused flags" % clip)


func test_hand_vertices_carry_the_flag_that_hides_them() -> void:
	var packed: PackedByteArray = _bank.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	for bone in Bank.BONES:
		var column: int = _bank.columns[bone]
		var hand := bone == "palm_L" or bone == "fist_L"
		var groups := {}
		for corner in 3:
			groups[packed[(column * 3 + corner) * 4 + 3]] = true
		# All three corners, also the one that mostly follows the forearm.
		assert_eq(groups.size(), 1, bone)
		assert_eq(groups.keys()[0] > 0, hand, bone)
	assert_eq(_bank.hide_at.size(), 2)


func test_mesh_keeps_the_two_heaviest_bones() -> void:
	var packed: PackedByteArray = _bank.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	var at: int = _bank.columns["palm_L"] * 3 * 4
	assert_eq(packed[at], _bank.columns["forearm_L"], "60% forearm comes first")
	assert_eq(packed[at + 1], _bank.columns["palm_L"])
	assert_eq(packed[at + 2], roundi(0.6 * 255))
	assert_eq(packed[at + 6], 255, "the next vertex belongs to one bone")
	var colors: PackedColorArray = _bank.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert_eq(colors[0], Color.WHITE, "white lets the instance values through")


func test_loops_wrap_and_one_shots_stop() -> void:
	var run: Dictionary = _bank.clips["Run"]
	assert_eq(_bank.row_of("Run", 15.0), float(run["row"]), "a full cycle is frame 0 again")
	assert_almost_eq(_bank.row_of("Run", 31.5), run["row"] + 1.5, 0.0001)
	assert_almost_eq(_bank.row_of("Run", -1.0), run["row"] + 14.0, 0.0001)
	assert_eq(_bank.row_of("Hit", 99.0), float(_bank.clips["Hit"]["row"] + 8))
	for clip: String in Bank.CLIPS:
		if not Bank.CLIPS[clip]:
			continue
		var info: Dictionary = _bank.clips[clip]
		for column in _bank.columns.size():
			var a := _matrix(_bank, column, info["row"])
			var b := _matrix(_bank, column, info["row"] + info["frames"])
			assert_true(a.is_equal_approx(b), "%s column %d closes" % [clip, column])


func test_poses_between_frames_and_the_muzzle() -> void:
	var a := _bank.bone_transform("Run", 2.0, "head").origin
	var b := _bank.bone_transform("Run", 3.0, "head").origin
	var middle := _bank.bone_transform("Run", 2.5, "head").origin
	assert_almost_eq(middle, a.lerp(b, 0.5), Vector3.ONE * 0.00001)
	# The mouth keeps its distance to the weapon's joint, whatever the pose.
	var lengths: Array[float] = []
	for frame in [0.0, 4.0, 11.0]:
		var joint := _bank.bone_transform("RunAim", frame, "weapon").origin
		lengths.append(joint.distance_to(_bank.muzzle("RunAim", frame)))
	assert_gt(lengths[0], 0.01)
	assert_almost_eq(lengths[1], lengths[0], 0.0001)
	assert_almost_eq(lengths[2], lengths[0], 0.0001)


func test_missing_parts_are_named() -> void:
	assert_eq(_problems_with(_built(Fixture.scene("Defeat")), "clip Defeat is missing"), 1)
	assert_eq(_problems_with(_built(Fixture.scene("pack")), "bone pack is missing"), 1)
	assert_gt(_built(Node3D.new()).problems.size(), 0, "an empty scene")


func test_broken_clips_are_named() -> void:
	var cases := {"lost keys": "Run", "does not close": "Aim", "not finite": "Idle"}
	for text: String in cases:
		var scene := Fixture.scene()
		var player := scene.get_node("AnimationPlayer") as AnimationPlayer
		var animation := player.get_animation(cases[text])
		var track := animation.find_track("rig/Skeleton3D:hips", Animation.TYPE_POSITION_3D)
		match text:
			"lost keys":
				animation.track_remove_key(track, 4)
				animation.track_remove_key(track, 4)
			"does not close":
				animation.track_set_key_value(track, 48, Vector3(0, 0.3, 0))
			"not finite":
				animation.track_set_key_value(track, 5, Vector3(0, INF, 0))
		assert_gt(_problems_with(_built(scene), text), 0, text)


func test_final_models() -> void:
	var found := 0
	for lod: String in LODS:
		var path: String = MODELS % lod
		if not FileAccess.file_exists(path):
			continue
		found += 1
		_check_final(lod, path)
	if found == 0:
		pending("the R5 models are not exported yet")
	else:
		assert_eq(found, LODS.size(), "both levels of detail")


func _check_final(lod: String, path: String) -> void:
	var bank := Bank.new()
	bank.setup(path)
	assert_eq(bank.problems, PackedStringArray(), lod)
	if not bank.is_ok():
		return
	assert_between(bank.triangles, LODS[lod][0], LODS[lod][1], "%s triangles" % lod)
	for map: Texture2D in [bank.base_color, bank.normal, bank.orm]:
		assert_eq(map.get_width(), TEXTURE_SIZE, "%s textures" % lod)
	for clip: String in Fixture.FRAMES:
		assert_eq(bank.clips[clip]["frames"], Fixture.FRAMES[clip], "%s %s" % [lod, clip])
		for frame in range(0, Fixture.FRAMES[clip], 5):
			var both := (
				bank.is_hidden(clip, frame, "palm_L") == bank.is_hidden(clip, frame, "fist_L")
			)
			assert_false(both, "%s %s %d shows one left hand" % [lod, clip, frame])
	var box := bank.mesh.get_aabb()
	assert_almost_eq(box.end.y, HEIGHT, 0.03, "%s height" % lod)
	assert_almost_eq(box.position.y, 0.0, 0.01, "%s stands on the ground" % lod)
	var scene := (load(path) as PackedScene).instantiate() as Node3D
	add_child_autofree(scene)
	for entry: Array in CHECKED:
		assert_lt(_worst_gap(bank, scene, entry[0], entry[1]), 0.0005, "%s %s" % [lod, entry])
	var aim := bank.muzzle("Aim", 0.0)
	assert_lt(aim.z, -0.15, "%s aims ahead of itself" % lod)
	assert_between(aim.y, 0.2, 0.7, "%s muzzle height" % lod)
	_check_import_kept_the_clips(lod, path, bank)


## Reads the GLB again without the importer: its matrices must be the imported ones.
func _check_import_kept_the_clips(lod: String, path: String, bank: Bank) -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	assert_eq(document.append_from_file(path, state), OK)
	var raw := Bank.new()
	var scene := document.generate_scene(state, Bank.FPS)
	raw.build(scene)
	scene.free()
	assert_eq(raw.rows, bank.rows, "%s rows" % lod)
	var worst := 0.0
	var a := raw.image.get_data().to_float32_array()
	var b := bank.image.get_data().to_float32_array()
	for i in mini(a.size(), b.size()):
		worst = maxf(worst, absf(a[i] - b[i]))
	assert_lt(worst, 0.0005, "%s: the import changed the clips" % lod)
