extends "res://prototypes/infantry/r5/r5_lane_base.gd"
## Environment B: the approved island showcase, light enough for a phone (P4-A6.0-R5-3). One
## 43.2 m length of land, baked by tools/art/r5/game/island.py, stands four times behind itself and
## scrolls; the last one always ends behind the headland, so nobody sees it jump back. Road, sea
## and sky are one quad each with a small shader. Everything except the soldiers is unlit.

const IslandProps := preload("res://prototypes/infantry/r5/r5_island_props.gd")
const Assets := preload("res://prototypes/infantry/r5/r5_island_assets.gd")
const SCENERY_SHADER := preload("res://prototypes/infantry/r5/shaders/env_scenery.gdshader")
const ROAD_SHADER := preload("res://prototypes/infantry/r5/shaders/env_road.gdshader")
const WATER_SHADER := preload("res://prototypes/infantry/r5/shaders/env_water.gdshader")
const SKY_SHADER := preload("res://prototypes/infantry/r5/shaders/env_sky.gdshader")
const SEGMENTS := 4
## The nearest length starts at least this far behind the army's front row, out of the picture
## even when the camera eases back for 300 soldiers.
const BEHIND := 22.0
## A length that starts beyond this shows its light version.
const FAR_FROM := -21.0
const CLOUD_DRIFT := 0.5
## The lit soldiers' light, matched to the baked one: a high warm sun behind the camera's right
## shoulder and a bright sky.
const SUN_FROM := Vector3(0.62, 1.45, 0.42)
const SUN_COLOR := Color(1.0, 0.95, 0.86)
const SUN_ENERGY := 1.0
const AMBIENT := Color(0.86, 0.9, 0.96)
const AMBIENT_ENERGY := 0.48

var _assets: Assets
var _segments: Array[MeshInstance3D] = []
var _scenery: ShaderMaterial
var _road: ShaderMaterial
var _water: ShaderMaterial
var _sky: ShaderMaterial


func _make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.75, 0.87, 0.93)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = AMBIENT_ENERGY
	return env


func _make_sun() -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.look_at_from_position(SUN_FROM, Vector3.ZERO)
	light.light_color = SUN_COLOR
	light.light_energy = SUN_ENERGY
	return light


func _make_props() -> Props:
	var island := IslandProps.new()
	island.assets = _assets
	return island


func _streaks() -> bool:
	return true


func setup(battle_def: BattleDef, data: DataRegistry = null) -> void:
	super(battle_def, data)
	# The robots stand on soft shadows of their own.
	warnings.boss_shadow = false


func _build_scenery() -> void:
	_assets = Assets.new()
	_scenery = _material(SCENERY_SHADER)
	for i in SEGMENTS:
		var node := _node("Land%d" % i, _assets.meshes["SegNear"], _scenery)
		_segments.append(node)
	_node("Isles", _assets.meshes["Isles"], _scenery)
	_road = _material(ROAD_SHADER)
	_node("Road", _quad(Vector2(battle.lane_width + 0.1, 150.0), 0.0, -48.0), _road)
	_water = _material(WATER_SHADER)
	_water.set_shader_parameter("shore", _assets.shore)
	_water.set_shader_parameter("noise", _assets.noise)
	_water.set_shader_parameter("seg_length", _assets.length)
	_water.set_shader_parameter("shore_half", _assets.shore_half)
	_node("Sea", _quad(Vector2(420.0, 240.0), _assets.sea_y, -85.0), _water)
	_sky = _material(SKY_SHADER)
	_sky.set_shader_parameter("clouds", _assets.clouds)
	_sky.set_shader_parameter("strip", _assets.cloud_strip)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var sky := _node("Sky", quad, _sky)
	# The shader puts the quad on the screen, so its place in the world must never cull it.
	sky.custom_aabb = AABB(Vector3.ONE * -500.0, Vector3.ONE * 1000.0)


func _place_road() -> void:
	var start := BEHIND + fposmod(scroll, _assets.length)
	for i in SEGMENTS:
		var z := start - i * _assets.length
		_segments[i].position.z = z
		_segments[i].mesh = _assets.meshes["SegNear" if z > FAR_FROM else "SegFar"]
	_road.set_shader_parameter("offset", start)
	_water.set_shader_parameter("offset", start)


func _animate() -> void:
	_scenery.set_shader_parameter("clock", clock)
	_water.set_shader_parameter("clock", clock)
	_sky.set_shader_parameter("drift", clock * CLOUD_DRIFT)


func _node(title: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


static func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


## A flat quad whose own coordinates are the world's, so its shader needs no node transform.
static func _quad(size: Vector2, y: float, z: float) -> PlaneMesh:
	var mesh := PlaneMesh.new()
	mesh.size = size
	mesh.center_offset = Vector3(0.0, y, z)
	return mesh
