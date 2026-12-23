extends RefCounted
## Every clip of an imported R5 GLB, sampled at 30 frames per second into one floating point
## texture that the army's vertex shader reads (P4-A6.0-R5-3). One texture row per frame. Each
## bone has three texels, the rows of the 3x4 matrix that takes a rest pose vertex of the model
## to game space (feet on y = 0, facing -z). A last texel says which hideable bones show.
##
## A clip hides a bone (the unused left hand) by keying its scale to 0. The texture keeps such a
## bone's unscaled matrix and clears its flag instead, so a cross-fade moves the hand along with
## the arm and swaps it halfway, where blending the zero scale would shrink it.
##
## The tracks are read directly, not through the AnimationPlayer, so what counts is what the
## import wrote. The import must keep every key: Godot's animation optimizer, on by default, drops
## keys and is reported as a problem.

const MeshBuilder := preload("res://prototypes/infantry/r5/r5_mesh.gd")
const FPS := 30.0
const TEXELS_PER_BONE := 3
const FLOATS_PER_TEXEL := 4
const MAX_BONES := 32
const MAX_HIDEABLE := 4
## The GLB faces +z and the army runs towards -z.
const TURN := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)))
## Clip names and whether each repeats. A repeating clip's last key equals its first.
const CLIPS := {
	"Idle": true,
	"Run": true,
	"Shoot": true,
	"RunShoot": true,
	"Hit": false,
	"Defeat": false,
	"Aim": true,
	"AimKick": true,
	"RunAim": true,
	"RunAimKick": true,
}
const BONES: Array[String] = [
	"root",
	"hips",
	"spine",
	"chest",
	"neck",
	"head",
	"shoulder_L",
	"shoulder_R",
	"upper_arm_L",
	"upper_arm_R",
	"forearm_L",
	"forearm_R",
	"hand_L",
	"hand_R",
	"thigh_L",
	"thigh_R",
	"shin_L",
	"shin_R",
	"foot_L",
	"foot_R",
	"weapon",
	"cape_back",
	"pack",
	"palm_L",
	"fist_L",
]
const LEG_BONES: Array[String] = ["thigh_L", "thigh_R", "shin_L", "shin_R", "foot_L", "foot_R"]
const WEAPON := "weapon"
## Largest gap allowed between a loop's first and last key, in metres or as a matrix entry.
const LOOP_GAP := 0.004
## Nothing on a 0.9 m soldier is further than this from its feet.
const REACH := 4.0

var mesh: ArrayMesh
var texture: ImageTexture
var image: Image
## Clip name -> {row, frames, loop}. The clip fills rows row .. row + frames; at 30 frames a
## second it lasts frames / 30 seconds.
var clips: Dictionary = {}
var base_color: Texture2D
var normal: Texture2D
var orm: Texture2D
## Skeleton bones, in the skeleton's order, and the texture column of each skinned one.
var bone_names: PackedStringArray = []
var columns: Dictionary = {}
## Rest pose joints of the hideable bones, in the order of the flags in the last texel.
var hide_at: PackedVector3Array = []
var leg_mask: int = 0
var rows: int = 0
var triangles: int = 0
var vertices: int = 0
## What is wrong with the model; empty for a good one.
var problems: PackedStringArray = []

var _skeleton: Skeleton3D
var _to_game := Transform3D.IDENTITY
var _parents_first: PackedInt32Array = []
var _column_bone: PackedInt32Array = []
var _inverse_bind: Array[Transform3D] = []
## Game space pose of every skeleton bone in every row, and 1 where a clip hides it.
var _poses: Array[Transform3D] = []
var _hidden: PackedByteArray = []
var _muzzle_on_weapon := Vector3.ZERO


## Loads an imported GLB. Everything wrong with it ends up in `problems` and in the error log.
func setup(glb_path: String) -> void:
	var scene := load(glb_path) as PackedScene if ResourceLoader.exists(glb_path) else null
	if scene == null:
		problems.append("cannot load the model")
	else:
		var root := scene.instantiate()
		build(root, _read_muzzle(glb_path))
		root.free()
	for problem in problems:
		push_error("%s: %s" % [glb_path, problem])


## Reads an instantiated model. `muzzle` is the gun's mouth in the rest pose, in the model's own
## space; without one the foremost point of the weapon is used.
func build(root: Node, rest_muzzle: Variant = null) -> void:
	var source := _find_skinned(root)
	var player := _first(root, "AnimationPlayer") as AnimationPlayer
	if source == null or player == null:
		problems.append("needs a skinned MeshInstance3D and an AnimationPlayer")
		return
	_skeleton = source.get_node(source.skeleton) as Skeleton3D
	_read_bones(source, root)
	_read_materials(source)
	_init_rows(player)
	var hide_of := _find_hideable()
	mesh = MeshBuilder.build(source.mesh, hide_of, problems)
	if mesh != null:
		var arrays := mesh.surface_get_arrays(0)
		vertices = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		triangles = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		_place_muzzle(arrays, rest_muzzle)
	_write_texture(hide_of)
	_skeleton = null


func is_ok() -> bool:
	return problems.is_empty()


## Row of a clip at a frame that may be fractional or, for a loop, beyond its end.
func row_of(clip: String, frame: float) -> float:
	var info: Dictionary = clips[clip]
	var frames := float(info["frames"])
	var at := fposmod(frame, frames) if info["loop"] else clampf(frame, 0.0, frames)
	return float(info["row"]) + at


## Pose of a bone in game space for a soldier standing on the origin, blended between frames as
## the shader does it. A hidden hand reports where it would be; see is_hidden.
func bone_transform(clip: String, frame: float, bone: String) -> Transform3D:
	var row := row_of(clip, frame)
	var whole := floori(row)
	var at := whole * bone_names.size() + bone_names.find(bone)
	var from := _poses[at]
	var part := row - whole
	if part <= 0.0:
		return from
	var to := _poses[at + bone_names.size()]
	return Transform3D(
		from.basis.x.lerp(to.basis.x, part),
		from.basis.y.lerp(to.basis.y, part),
		from.basis.z.lerp(to.basis.z, part),
		from.origin.lerp(to.origin, part)
	)


func is_hidden(clip: String, frame: float, bone: String) -> bool:
	var row := roundi(row_of(clip, frame))
	return _hidden[row * bone_names.size() + bone_names.find(bone)] == 1


## Mouth of the gun in game space for a soldier standing on the origin.
func muzzle(clip: String, frame: float) -> Vector3:
	return bone_transform(clip, frame, WEAPON) * _muzzle_on_weapon


func texture_bytes() -> int:
	return 0 if image == null else image.get_data_size()


func _find_skinned(root: Node) -> MeshInstance3D:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.skin != null and instance.get_node_or_null(instance.skeleton) is Skeleton3D:
			return instance
	return null


func _first(root: Node, type: String) -> Node:
	var found := root.find_children("*", type, true, false)
	return found[0] if not found.is_empty() else null


## Transform of `node` within `root`, which need not be in a scene tree.
func _within(node: Node3D, root: Node) -> Transform3D:
	var out := Transform3D.IDENTITY
	var at: Node = node
	while at != root and at != null:
		if at is Node3D:
			out = (at as Node3D).transform * out
		at = at.get_parent()
	return out


func _read_bones(source: MeshInstance3D, root: Node) -> void:
	_to_game = TURN * _within(source, root)
	for b in _skeleton.get_bone_count():
		bone_names.append(_skeleton.get_bone_name(b))
	_parents_first = _skeleton.get_parentless_bones()
	var at := 0
	while at < _parents_first.size():
		_parents_first.append_array(_skeleton.get_bone_children(_parents_first[at]))
		at += 1
	for wanted in BONES:
		if not wanted in bone_names:
			problems.append("bone %s is missing" % wanted)
	var skin := source.skin
	if skin.get_bind_count() > MAX_BONES:
		problems.append("%d bones, at most %d" % [skin.get_bind_count(), MAX_BONES])
	for i in skin.get_bind_count():
		var bone := skin.get_bind_bone(i)
		if bone < 0:
			bone = _skeleton.find_bone(skin.get_bind_name(i))
		if bone < 0:
			problems.append("skin bind %d has no bone" % i)
			bone = 0
		_column_bone.append(bone)
		_inverse_bind.append(skin.get_bind_pose(i))
		columns[bone_names[bone]] = i
		if bone_names[bone] in LEG_BONES:
			leg_mask |= 1 << i


func _read_materials(source: MeshInstance3D) -> void:
	var material := source.get_active_material(0) as BaseMaterial3D
	if material != null:
		base_color = material.albedo_texture
		normal = material.normal_texture
		orm = material.roughness_texture
	for entry: Array in [[base_color, "base colour"], [normal, "normal"], [orm, "ORM"]]:
		if entry[0] == null:
			problems.append("the material has no %s texture" % entry[1])


## Samples all clips, in the order of CLIPS. Each clip has a row for its last key too, so the
## shader can always blend with the next row and never has to wrap.
func _init_rows(player: AnimationPlayer) -> void:
	for clip: String in CLIPS:
		if not player.has_animation(clip):
			problems.append("clip %s is missing" % clip)
			continue
		var animation := player.get_animation(clip)
		var length := animation.length * FPS
		var frames := roundi(length)
		if frames < 1 or absf(length - frames) > 0.01:
			problems.append("clip %s lasts %.3f frames, not a whole number" % [clip, length])
			frames = maxi(frames, 1)
		_check_keys(clip, animation, frames)
		clips[clip] = {"row": rows, "frames": frames, "loop": CLIPS[clip]}
		for frame in frames + 1:
			_sample(animation, minf(frame / FPS, animation.length))
		rows += frames + 1
		if CLIPS[clip]:
			_check_loop(clip)


func _sample(animation: Animation, time: float) -> void:
	# A track is left out of the file when its bone stays at rest, so start from the rest pose.
	_skeleton.reset_bone_poses()
	for track in animation.get_track_count():
		var path := animation.track_get_path(track)
		if path.get_subname_count() == 0:
			continue
		var bone := _skeleton.find_bone(path.get_subname(0))
		if bone < 0:
			continue
		match animation.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				var at := animation.position_track_interpolate(track, time)
				_skeleton.set_bone_pose_position(bone, at * _skeleton.motion_scale)
			Animation.TYPE_ROTATION_3D:
				var turn := animation.rotation_track_interpolate(track, time)
				_skeleton.set_bone_pose_rotation(bone, turn)
			Animation.TYPE_SCALE_3D:
				var size := animation.scale_track_interpolate(track, time)
				_skeleton.set_bone_pose_scale(bone, size)
	for bone in bone_names.size():
		var hidden := _skeleton.get_bone_pose_scale(bone).x < 0.5
		if hidden:
			_skeleton.set_bone_pose_scale(bone, Vector3.ONE)
		_hidden.append(1 if hidden else 0)
	# Outside a scene tree get_bone_global_pose does not notice new poses, so chain them here.
	var base := _poses.size()
	_poses.resize(base + bone_names.size())
	for bone in _parents_first:
		var parent := _skeleton.get_bone_parent(bone)
		var above := _to_game if parent < 0 else _poses[base + parent]
		_poses[base + bone] = above * _skeleton.get_bone_pose(bone)


func _check_keys(clip: String, animation: Animation, frames: int) -> void:
	for track in animation.get_track_count():
		if animation.track_get_key_count(track) < frames:
			problems.append("clip %s lost keys: turn off optimizer/enabled in the import" % clip)
			return


func _check_loop(clip: String) -> void:
	var first: int = clips[clip]["row"] * bone_names.size()
	var last: int = first + clips[clip]["frames"] * bone_names.size()
	for bone in bone_names.size():
		var a := _poses[first + bone]
		var b := _poses[last + bone]
		var gap := maxf(a.origin.distance_to(b.origin), a.basis.x.distance_to(b.basis.x))
		gap = maxf(gap, a.basis.y.distance_to(b.basis.y))
		if gap > LOOP_GAP or _hidden[first + bone] != _hidden[last + bone]:
			problems.append(
				"clip %s does not close: %s is off by %.4f" % [clip, bone_names[bone], gap]
			)
			return


## Texture column -> 1..4 for the skinned bones some clip hides.
func _find_hideable() -> Dictionary:
	var out := {}
	for column in _column_bone.size():
		var bone := _column_bone[column]
		for row in rows:
			if _hidden[row * bone_names.size() + bone] == 0:
				continue
			if out.size() == MAX_HIDEABLE:
				problems.append("more than %d bones are hidden by scale 0" % MAX_HIDEABLE)
				return out
			out[column] = out.size() + 1
			hide_at.append(_inverse_bind[column].affine_inverse().origin)
			break
	return out


func _write_texture(hide_of: Dictionary) -> void:
	var width := _column_bone.size() * TEXELS_PER_BONE + 1
	var data := PackedFloat32Array()
	data.resize(width * rows * FLOATS_PER_TEXEL)
	var bad := 0
	for row in rows:
		var base := row * bone_names.size()
		for column in _column_bone.size():
			var m := _poses[base + _column_bone[column]] * _inverse_bind[column]
			var o := (row * width + column * TEXELS_PER_BONE) * FLOATS_PER_TEXEL
			for axis in 3:
				data[o + axis * 4] = m.basis.x[axis]
				data[o + axis * 4 + 1] = m.basis.y[axis]
				data[o + axis * 4 + 2] = m.basis.z[axis]
				data[o + axis * 4 + 3] = m.origin[axis]
			if not m.is_finite() or m.origin.length() > REACH:
				bad += 1
			var flag: int = hide_of.get(column, 0)
			if flag > 0:
				var at := (row * width + width - 1) * FLOATS_PER_TEXEL + flag - 1
				data[at] = 1.0 - _hidden[base + _column_bone[column]]
	if bad > 0:
		problems.append("%d bone matrices are not finite or out of reach" % bad)
	if rows == 0:
		return
	image = Image.create_from_data(width, rows, false, Image.FORMAT_RGBAF, data.to_byte_array())
	texture = ImageTexture.create_from_image(image)


## Fixes the gun's mouth to the weapon bone.
func _place_muzzle(arrays: Array, rest_muzzle: Variant) -> void:
	if not columns.has(WEAPON):
		return
	var column: int = columns[WEAPON]
	var point := Vector3(0, 0, -INF)
	if rest_muzzle is Vector3:
		point = rest_muzzle
	else:
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		for v in positions.size():
			if bones[v * 4] == column and positions[v].z > point.z:
				point = positions[v]
	_muzzle_on_weapon = _inverse_bind[column] * point


## The muzzle from the statistics file beside the model, or null.
func _read_muzzle(glb_path: String) -> Variant:
	var path := glb_path.get_base_dir().path_join("infantry_r5_stats.json")
	if not FileAccess.file_exists(path):
		return null
	var stats: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var value: Variant = stats.get("muzzle") if stats is Dictionary else null
	if value is Dictionary:
		value = value.get("point", value.get("position"))
	if value is Array and value.size() == 3:
		return Vector3(value[0], value[1], value[2])
	return null
