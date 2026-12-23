extends SceneTree
## Renders the R5 game models through the army's own renderer to PNG files, one soldier in the
## middle, so they can be laid beside Blender's pictures of the same shots (P4-A6.0-R5-3). No UI.
## Needs a real GL context (a display or Xvfb). Example:
##
##   godot --path . --rendering-driver opengl3 -s prototypes/infantry/r5/r5_compare_cli.gd -- \
##       --out build/compare --lods standard,lite --light island --passes look
##
##   --out DIR        where <lod>_<light>_<shot>[_<pass>].png go; shots.json there lists clip,
##                    key, camera and lights of every picture, for the Blender side to repeat.
##                    The PNG has no background; its colours are premultiplied by its alpha
##   --lods A,B       standard, lite
##   --light NAME     lane or island (that environment's own sun and ambient), left, right (only
##                    a sun from that side of the picture: tests the normal map)
##   --passes A,B     look (the game's shader); base, normal (world space), rough, metal, ao: the
##                    textures' values as they arrive on the model, without light
##   --shots A,B      only these
##   --half           half-size textures
##   --maps NAME      phone (the ETC2 files an APK carries, unpacked by a desktop driver) or
##                    png (uncompressed); otherwise this machine's own imported files
##   --no-normal-map
##   --set K=V,K=V    float parameters of the army shader, for trying a value
##   --bones FILE     also writes every bone's matrix in every frame of every clip

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Renderer := preload("res://prototypes/infantry/r5/r5_renderer.gd")
const LaneBase := preload("res://prototypes/infantry/r5/r5_lane_base.gd")
const Textures := preload("res://prototypes/infantry/r5/r5_textures.gd")
const Lane := preload("res://prototypes/infantry/r5/r5_lane.gd")
const Island := preload("res://prototypes/infantry/r5/r5_island.gd")
const MODEL := "res://prototypes/infantry/r5/models/infantry_r5_%s.glb"
const MIDDLE := Vector3(0.0, 0.43, 0.0)
## Clip and key of the two poses compared, by the first word of a shot's name.
const POSES := {"hold": ["Aim", 0], "run": ["RunShoot", 4]}
## Degrees round the soldier (0 looks at the face, 90 at his left side, 180 at his back) and up.
const VIEWS := {
	"front": Vector2(0, 6),
	"q45": Vector2(38, 8),
	"side": Vector2(90, 6),
	"back": Vector2(180, 8),
	"game": Vector2(180, 38),
}
const NEAR_SIZE := 720
const NEAR_FOV := 20.0
const NEAR_ACROSS := 1.06
## The army's camera stands about this far away and its soldiers are 60 to 90 pixels tall.
const FAR_DISTANCE := 9.0
const FAR_ACROSS := 1.25
const FAR_TALL: Array[int] = [90, 60]
const SOLDIER_HEIGHT := 0.871
const SIDE_LIGHT := Vector3(1.0, 0.35, 0.0)
const PASS_CODE := {
	"base": "texture(base_map, UV).rgb",
	"normal": "(INV_VIEW_MATRIX * vec4(n, 0.0)).xyz * 0.5 + 0.5",
	"rough": "vec3(texture(orm_map, UV).g)",
	"metal": "vec3(texture(orm_map, UV).b)",
	"ao": "vec3(texture(orm_map, UV).r)",
}

var _options := {"out": "", "lods": "standard,lite", "light": "island", "passes": "look"}
var _view: SubViewport
var _camera: Camera3D
var _environment: Environment
var _sun: DirectionalLight3D
var _light: Dictionary = {}


func _initialize() -> void:
	var words := OS.get_cmdline_user_args()
	var at := 0
	while at < words.size():
		var key := words[at].trim_prefix("--")
		if key in ["half", "no-normal-map"]:
			_options[key] = "on"
		elif at + 1 < words.size():
			at += 1
			_options[key] = words[at]
		at += 1
	if _option("out").is_empty() or DirAccess.make_dir_recursive_absolute(_option("out")) != OK:
		push_error("--out DIR is needed; the top of r5_compare_cli.gd lists the options")
		quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	_build_stage()
	var wanted := _shots()
	var light := _option("light")
	_set_light(light)
	_write_json(
		_option("out").path_join("shots.json"), {"shots": wanted, "lights": _lights_written()}
	)
	for lod in _option("lods").split(","):
		var bank := Bank.new()
		bank.setup(MODEL % lod)
		_swap_maps(bank, _option("maps"))
		var soldier := Renderer.new()
		_view.add_child(soldier)
		soldier.setup(bank, 1)
		soldier.set_half_textures(_options.has("half"))
		soldier.set_normal_map(not _options.has("no-normal-map"))
		if light in ["left", "right"]:
			# Only the sun, or the shader's own fill lights would hide which side is lit.
			soldier.set_param("fill", Vector3.ZERO)
			for key: String in ["lamp", "sheen", "rim", "metal_shine"]:
				soldier.set_param(key, 0.0)
		for pair in _option("set").split(",", false):
			soldier.set_param(pair.get_slice("=", 0), pair.get_slice("=", 1).to_float())
		for pass_name in _option("passes").split(","):
			_use_pass(soldier, pass_name)
			for shot: Dictionary in wanted:
				var words := PackedStringArray([lod, light, shot["name"]])
				if pass_name != "look":
					words.append(pass_name)
				await _shoot(soldier, shot, "_".join(words) + ".png")
		var calls := _view.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		)
		print("r5_compare %s, %d draw calls, %s" % [lod, calls, soldier.stats()])
		if _options.has("bones") and lod == "standard":
			_write_bones(bank, _option("bones"))
		soldier.free()
	quit()


func _option(key: String) -> String:
	return _options.get(key, "")


func _build_stage() -> void:
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_camera = Camera3D.new()
	_view.add_child(_camera)
	_environment = Environment.new()
	var world := WorldEnvironment.new()
	world.environment = _environment
	_view.add_child(world)
	_sun = DirectionalLight3D.new()
	_view.add_child(_sun)


## Every picture's clip, key, camera (game space, square) and size in pixels.
func _shots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var only := _option("shots").split(",", false)
	for pose: String in POSES:
		for view: String in VIEWS:
			var angles: Vector2 = VIEWS[view]
			var distance := NEAR_ACROSS * 0.5 / tan(deg_to_rad(NEAR_FOV * 0.5))
			out.append(_shot("%s_%s" % [pose, view], pose, angles, distance, NEAR_FOV, NEAR_SIZE))
		for tall in FAR_TALL:
			for view: String in ["game", "q45"]:
				var angles := Vector2(VIEWS[view].x, VIEWS["game"].y)
				# Seen from above the soldier looks shorter than he is.
				var size := roundi(tall * FAR_ACROSS / SOLDIER_HEIGHT)
				var fov := rad_to_deg(2.0 * atan(FAR_ACROSS * 0.5 / FAR_DISTANCE))
				var title := "%s_far%d_%s" % [pose, tall, view]
				out.append(_shot(title, pose, angles, FAR_DISTANCE, fov, size))
	return out.filter(
		func(shot: Dictionary) -> bool: return only.is_empty() or shot["name"] in only
	)


func _shot(
	title: String, pose: String, angles: Vector2, distance: float, fov: float, size: int
) -> Dictionary:
	var round_him := deg_to_rad(angles.x)
	var up := deg_to_rad(angles.y)
	# He faces -z, so his left is -x.
	var toward := Vector3(-sin(round_him) * cos(up), sin(up), -cos(round_him) * cos(up))
	var eye := MIDDLE + toward * distance
	return {
		"name": title,
		"clip": POSES[pose][0],
		"key": POSES[pose][1],
		"eye": [eye.x, eye.y, eye.z],
		"at": [MIDDLE.x, MIDDLE.y, MIDDLE.z],
		"fov": fov,
		"size": size,
	}


## The sun's direction (towards it), its colour and the ambient light of every choice.
func _lights() -> Dictionary:
	var out := {}
	for title: String in ["lane", "island"]:
		var from: LaneBase = Lane.new() if title == "lane" else Island.new()
		var sun: DirectionalLight3D = from.call("_make_sun")
		var environment: Environment = from.call("_make_environment")
		out[title] = {
			"toward": sun.transform.basis.z.normalized(),
			"color": sun.light_color,
			"energy": sun.light_energy,
			"ambient": environment.ambient_light_color,
			"ambient_energy": environment.ambient_light_energy,
		}
		sun.free()
		from.free()
	for title: String in ["left", "right"]:
		out[title] = {
			"toward": Vector3.ZERO,
			"color": Color.WHITE,
			"energy": 1.0,
			"ambient": Color.BLACK,
			"ambient_energy": 0.0,
		}
	return out


## The same for the Blender side.
func _lights_written() -> Dictionary:
	var out := {}
	var lights := _lights()
	for title: String in lights:
		var from: Dictionary = lights[title]
		var toward: Vector3 = from["toward"]
		var color: Color = from["color"]
		var ambient: Color = from["ambient"]
		out[title] = {
			"toward": [toward.x, toward.y, toward.z],
			"color": [color.r, color.g, color.b],
			"energy": from["energy"],
			"ambient_energy": from["ambient_energy"],
			"ambient": [ambient.r, ambient.g, ambient.b],
		}
	return out


func _set_light(title: String) -> void:
	_light = _lights()[title]
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color.BLACK
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = _light["ambient"]
	_environment.ambient_light_energy = _light["ambient_energy"]
	_sun.light_color = _light["color"]
	_sun.light_energy = _light["energy"]


## A side light moves with the camera, so its pictures always show the same side lit.
func _aim_sun() -> void:
	var toward: Vector3 = _light["toward"]
	if toward == Vector3.ZERO:
		var side := SIDE_LIGHT if _option("light") == "right" else SIDE_LIGHT * Vector3(-1, 1, 1)
		toward = _camera.global_basis * side
	_sun.look_at_from_position(toward, Vector3.ZERO)


func _swap_maps(bank: Bank, kind: String) -> void:
	if kind.is_empty():
		return
	for slot: String in ["base_color", "normal", "orm"]:
		var usual: Texture2D = bank.get(slot)
		if kind == "png":
			var image := Image.load_from_file(ProjectSettings.globalize_path(usual.resource_path))
			image.generate_mipmaps()
			bank.set(slot, ImageTexture.create_from_image(image))
			continue
		bank.set(slot, Textures.as_on_phone(usual))


## Replaces the shader's light by the plain value of one texture; the vertex part stays.
func _use_pass(soldier: Renderer, title: String) -> void:
	var shader := Renderer.SHADER
	if title != "look":
		var code := Renderer.SHADER.code
		code = code.get_slice("void light()", 0)
		code = code.replace("render_mode cull_back", "render_mode cull_back, unshaded")
		var end := code.rfind("}")
		code = code.left(end) + "\tALBEDO = %s;\n\tEMISSION = vec3(0.0);\n}\n" % PASS_CODE[title]
		shader = Shader.new()
		shader.code = code
	(soldier.material_override as ShaderMaterial).shader = shader


func _shoot(soldier: Renderer, shot: Dictionary, file: String) -> void:
	_view.size = Vector2i.ONE * int(shot["size"])
	_camera.fov = shot["fov"]
	_camera.look_at_from_position(_vector(shot["eye"]), _vector(shot["at"]))
	_aim_sun()
	soldier.set_clip(shot["clip"], "", 0.0)
	var none := PackedFloat32Array([0.0])
	var one := PackedFloat32Array([1.0])
	var phase := PackedFloat32Array([float(shot["key"]) / soldier.clip_seconds() / Bank.FPS])
	soldier.draw(1, none, none, none, phase, none, one)
	for i in 3:
		await process_frame
	_view.get_texture().get_image().save_png(_option("out").path_join(file))


## Rest pose to game space of every bone in every frame, as rows of 3x4 matrices.
func _write_bones(bank: Bank, path: String) -> void:
	var out := {}
	for clip: String in bank.clips:
		var bones := {}
		for bone in bank.bone_names:
			var frames: Array = []
			for frame in int(bank.clips[clip]["frames"]) + 1:
				# A loop's own last key, not the wrapped first one.
				var at := minf(frame, bank.clips[clip]["frames"] - 0.0001)
				var m := bank.bone_transform(clip, at, bone)
				var shown := 0 if bank.is_hidden(clip, at, bone) else 1
				frames.append(_numbers([m.basis.x, m.basis.y, m.basis.z, m.origin]) + [shown])
			bones[bone] = frames
		out[clip] = bones
	_write_json(path, out)


static func _numbers(vectors: Array[Vector3]) -> Array:
	var out: Array = []
	for v in vectors:
		out.append_array([v.x, v.y, v.z])
	return out


static func _vector(from: Array) -> Vector3:
	return Vector3(from[0], from[1], from[2])


static func _write_json(path: String, value: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s" % path)
		return
	file.store_string(JSON.stringify(value, " "))
