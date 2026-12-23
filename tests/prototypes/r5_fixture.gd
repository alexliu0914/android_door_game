extends RefCounted
## Builds in code what the importer makes of an R5 GLB: a skinned mesh with the contract's
## skeleton, clips and textures, so the bone bank is tested before and without the real models.
## Every bone carries one triangle; the two left hands also share a vertex with the forearm.

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const FRAMES := {
	"Idle": 48,
	"Run": 15,
	"Shoot": 30,
	"RunShoot": 30,
	"Hit": 8,
	"Defeat": 24,
	"Aim": 48,
	"AimKick": 48,
	"RunAim": 15,
	"RunAimKick": 15,
}
const PARENTS := {
	"hips": "root",
	"spine": "hips",
	"chest": "spine",
	"neck": "chest",
	"head": "neck",
	"shoulder_L": "chest",
	"shoulder_R": "chest",
	"upper_arm_L": "shoulder_L",
	"upper_arm_R": "shoulder_R",
	"forearm_L": "upper_arm_L",
	"forearm_R": "upper_arm_R",
	"hand_L": "forearm_L",
	"hand_R": "forearm_R",
	"thigh_L": "hips",
	"thigh_R": "hips",
	"shin_L": "thigh_L",
	"shin_R": "thigh_R",
	"foot_L": "shin_L",
	"foot_R": "shin_R",
	"weapon": "hand_R",
	"cape_back": "chest",
	"pack": "chest",
	"palm_L": "hand_L",
	"fist_L": "hand_L",
}
const BONE_LENGTH := 0.07


## The caller frees the scene. `without` leaves out one bone or one clip by name.
static func scene(without: String = "") -> Node3D:
	var root := Node3D.new()
	var rig := Node3D.new()
	rig.name = "rig"
	root.add_child(rig)
	var skeleton := _skeleton(without)
	rig.add_child(skeleton)
	var instance := MeshInstance3D.new()
	instance.name = "soldier"
	instance.mesh = _mesh(skeleton)
	instance.skin = skeleton.create_skin_from_rest_transforms()
	skeleton.add_child(instance)
	instance.skeleton = NodePath("..")
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	var library := AnimationLibrary.new()
	for clip: String in FRAMES:
		if clip != without:
			library.add_animation(clip, _animation(clip, skeleton))
	player.add_animation_library("", library)
	return root


static func _skeleton(without: String) -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	for bone in Bank.BONES:
		if bone == without:
			continue
		var index := skeleton.add_bone(bone)
		var side := 0.4 if bone.ends_with("_L") else (-0.4 if bone.ends_with("_R") else 0.0)
		var turn := Basis.from_euler(Vector3(0.1, 0.2, side))
		var hand := bone == "palm_L" or bone == "fist_L"
		var at := Vector3.ZERO if hand or bone == "root" else Vector3(side * 0.1, BONE_LENGTH, 0)
		skeleton.set_bone_rest(index, Transform3D(Basis() if hand else turn, at))
	for bone: String in PARENTS:
		var index := skeleton.find_bone(bone)
		if index >= 0:
			skeleton.set_bone_parent(index, skeleton.find_bone(PARENTS[bone]))
	skeleton.reset_bone_poses()
	return skeleton


static func _mesh(skeleton: Skeleton3D) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uv := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var forearm := skeleton.find_bone("forearm_L")
	for bone in skeleton.get_bone_count():
		var joint := skeleton.get_bone_global_rest(bone).origin
		var hand := skeleton.get_bone_name(bone) in ["palm_L", "fist_L"]
		for corner in 3:
			var offset := Vector3(0.03 * (corner % 2), 0.03 * (corner / 2), 0.02 * corner)
			positions.append(joint + offset)
			normals.append(Vector3.BACK)
			tangents.append_array([1.0, 0.0, 0.0, 1.0])
			uv.append(Vector2(corner % 2, corner / 2))
			var share := 0.6 if hand and corner == 0 else 0.0
			bones.append_array([bone, forearm, 0, 0])
			weights.append_array([1.0 - share, share, 0.0, 0.0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(range(positions.size()))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material())
	return mesh


static func _material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	var image := Image.create_empty(8, 8, true, Image.FORMAT_RGB8)
	image.fill(Color(0.2, 0.4, 0.8))
	image.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.normal_texture = ImageTexture.create_from_image(image)
	material.roughness_texture = ImageTexture.create_from_image(image)
	return material


static func _animation(clip: String, skeleton: Skeleton3D) -> Animation:
	var frames: int = FRAMES[clip]
	var animation := Animation.new()
	animation.length = frames / Bank.FPS
	var aims := clip.contains("Aim") or clip.contains("Shoot")
	for bone in skeleton.get_bone_count():
		var name := skeleton.get_bone_name(bone)
		var path := NodePath("rig/Skeleton3D:" + name)
		var rest := skeleton.get_bone_rest(bone)
		if name == ("fist_L" if aims else "palm_L"):
			var scale_track := animation.add_track(Animation.TYPE_SCALE_3D)
			animation.track_set_path(scale_track, path)
			for frame in frames + 1:
				animation.scale_track_insert_key(scale_track, frame / Bank.FPS, Vector3.ZERO)
		# As in a real file, some bones keep their rest pose and have no track.
		if bone % 4 == 3:
			continue
		var turns := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(turns, path)
		for frame in frames + 1:
			var swing := sin(TAU * frame / frames + bone) * 0.3
			if not Bank.CLIPS[clip]:
				swing = 0.4 * frame / frames
			var turn := rest.basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, swing)
			animation.rotation_track_insert_key(turns, frame / Bank.FPS, turn)
		if name == "hips":
			var moves := animation.add_track(Animation.TYPE_POSITION_3D)
			animation.track_set_path(moves, path)
			for frame in frames + 1:
				var bob := Vector3(0, 0.02 * sin(TAU * frame / frames), 0)
				animation.position_track_insert_key(moves, frame / Bank.FPS, rest.origin + bob)
	return animation
