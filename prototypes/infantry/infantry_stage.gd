extends Node3D
## The P4-A6.0 preview stage: an army of prototype infantry standing in the game's own round
## formation, under the game's camera and light, with no sim behind it. Everything a soldier
## shows (its slot, step phase, shot timing) comes from its stable id alone, so adding or removing
## soldiers never makes the others jump, and no sim RNG is touched.

enum Model { NEW, OLD }
enum Anim { IDLE, RUN, SHOOT, RUN_SHOOT }

const QUALITIES: Array[String] = ["lite", "standard", "high"]
const MODEL_DIR := "res://prototypes/infantry/models/"
const STATS_PATH := MODEL_DIR + "infantry_stats.json"
const InfantryRenderer := preload("res://prototypes/infantry/infantry_renderer.gd")
const SHADOW_SHADER := preload("res://prototypes/infantry/shaders/contact_shadow.gdshader")
const CAPACITY := SoldierStore.CAPACITY
## Step cycles (a left and a right step) per second.
const RUN_CADENCE := 2.3
const IDLE_CADENCE := 0.3
## How much one soldier's cadence may differ from the average, so the army drifts out of step.
const CADENCE_SPREAD := 0.07
const SHOTS_PER_SECOND := 3.0
const KICK_SECONDS := 0.08
const FLASH_SECONDS := 0.12
const SWAY_METRES := 2.4
const SWAY_SECONDS := 5.0
const SHADOW_SIZE := Vector2(0.62, 0.52)
## Irrational steps give every id its own well spread phase without any random numbers.
const PHASE_STEP := 0.6180339887
const CADENCE_STEP := 0.7548776662
const SHOT_STEP := 0.5698402910

var quality: int = 1
var model: Model = Model.NEW
var anim: Anim = Anim.IDLE
var shadow: bool = false
var sway: bool = false
var closeup: bool = false
## Close-up camera: degrees about the soldier (0 looks at its face), metres away, metres up.
var orbit := Vector3(0.0, 2.3, 0.75)
## Degrees per second the close-up camera circles the soldier.
var orbit_speed: float = 0.0
## Size of the new model, 1 = 0.9 m tall. A review aid: a shorter soldier hides less of the one
## in front of it. Slots and spacing stay the game's.
var model_scale: float = 1.0
## Microseconds the last frame spent filling the instance buffers.
var fill_usec: int = 0

var _meshes: Array[Mesh] = []
var _stats: Dictionary = {}
var _slots := PackedVector2Array()
var _alive := PackedByteArray()
var _ids := PackedInt32Array()
var _new: MultiMeshInstance3D
var _old: EntityRenderer
var _shadows: MultiMeshInstance3D
var _shadow_buffer := PackedFloat32Array()
var _x := PackedFloat32Array()
var _z := PackedFloat32Array()
var _flash := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _kick := PackedFloat32Array()
var _stride: float = 0.0
var _clock: float = 0.0
var _run: float = 0.0
var _front: float = 0.0
var _squad_x: float = 0.0
var _flash_left: float = 0.0

@onready var _camera: BattleCamera = $Camera3D
@onready var _lane: MeshInstance3D = $Lane


func _ready() -> void:
	var battle := DataRegistry.load_dir().battle
	(_lane.mesh as PlaneMesh).size.x = battle.lane_width
	_slots = Formation.hex_points(battle.formation_spacing, CAPACITY)
	_stats = JSON.parse_string(FileAccess.get_file_as_string(STATS_PATH))
	for q in QUALITIES:
		_meshes.append(load_mesh(q))
	_new = InfantryRenderer.new()
	_new.name = "Infantry"
	add_child(_new)
	_new.setup(_meshes[quality], CAPACITY, _stats["waist_y"])
	_old = EntityRenderer.new()
	_old.name = "OldSoldiers"
	add_child(_old)
	# The soldier of v0.1.7, set up exactly as view/battle_view.gd does.
	_old.setup(SoldierMesh.build(), Color(0.2, 0.55, 0.95), CAPACITY, 0.45, false)
	_old.set_vertex_shade(true)
	_shadows = _make_shadows()
	add_child(_shadows)
	_alive.resize(CAPACITY)
	_x.resize(CAPACITY)
	_z.resize(CAPACITY)
	_flash.resize(CAPACITY)
	_phase.resize(CAPACITY)
	_kick.resize(CAPACITY)
	set_count(30)
	snap()


## The single mesh of an imported infantry GLB.
static func load_mesh(quality_name: String) -> Mesh:
	var scene: PackedScene = load(MODEL_DIR + "infantry_%s.glb" % quality_name)
	var root := scene.instantiate()
	var found := root.find_children("*", "MeshInstance3D", true, false)
	var mesh: Mesh = (found[0] as MeshInstance3D).mesh
	root.free()
	return mesh


func mesh_of(index: int) -> Mesh:
	return _meshes[index]


func soldier_count() -> int:
	return _ids.size()


## Fills the lowest free ids or drops the highest ones until `n` soldiers stand.
func set_count(n: int) -> void:
	var have := _ids.size()
	var target := clampi(n, 0, CAPACITY)
	var id := 0
	while have < target and id < CAPACITY:
		if _alive[id] == 0:
			_alive[id] = 1
			have += 1
		id += 1
	id = CAPACITY - 1
	while have > target and id >= 0:
		if _alive[id] == 1:
			_alive[id] = 0
			have -= 1
		id -= 1
	_rebuild_ids()


## Takes `n` soldiers out from all over the formation, as losses do in a fight.
func remove_scattered(n: int) -> void:
	var left := mini(n, _ids.size())
	var probe := 0
	while left > 0:
		var id := int(fposmod(probe * PHASE_STEP, 1.0) * CAPACITY)
		probe += 1
		if _alive[id] == 1:
			_alive[id] = 0
			left -= 1
	_rebuild_ids()


## What each standing soldier shows this frame, by id: Vector3(x, z, step phase).
func snapshot() -> Dictionary:
	var out := {}
	for i in _ids.size():
		out[_ids[i]] = Vector3(_x[i], _z[i], _phase[i])
	return out


func set_quality(index: int) -> void:
	quality = clampi(index, 0, QUALITIES.size() - 1)
	_new.set_model(_meshes[quality])


func set_animated(on: bool) -> void:
	_new.set_animated(on)


## Whole-squad flash, as after a gate; `seconds` 0 uses the default length.
func flash(seconds: float = 0.0) -> void:
	_flash_left = seconds if seconds > 0.0 else FLASH_SECONDS


## Jumps every eased value to its target, so a capture does not show a transition.
func snap() -> void:
	_run = 1.0 if _is_running() else 0.0
	_front = _front_of_formation()
	# The camera frames the positions of this count, not the ones drawn last frame.
	_fill()
	_camera.reset()
	for i in 120:
		_follow_camera(1.0 / 30.0)


func _process(delta: float) -> void:
	_clock += delta
	_run = move_toward(_run, 1.0 if _is_running() else 0.0, delta * 4.0)
	_stride += delta * lerpf(IDLE_CADENCE, RUN_CADENCE, _run)
	_front = lerpf(_front, _front_of_formation(), 1.0 - exp(-6.0 * delta))
	_squad_x = sin(_clock * TAU / SWAY_SECONDS) * SWAY_METRES if sway else 0.0
	_flash_left = maxf(_flash_left - delta, 0.0)
	var started := Time.get_ticks_usec()
	_fill()
	_draw()
	fill_usec = Time.get_ticks_usec() - started
	orbit.x = fposmod(orbit.x + orbit_speed * delta, 360.0)
	if closeup:
		_orbit_camera()
	else:
		_follow_camera(delta)


func _is_running() -> bool:
	return anim == Anim.RUN or anim == Anim.RUN_SHOOT


func _is_shooting() -> bool:
	return anim == Anim.SHOOT or anim == Anim.RUN_SHOOT


func _rebuild_ids() -> void:
	_ids.clear()
	for id in CAPACITY:
		if _alive[id] == 1:
			_ids.append(id)


## The game puts the formation's front row on z = 0 (sim/formation.gd).
func _front_of_formation() -> float:
	var front := INF
	for id in _ids:
		front = minf(front, _slots[id].y)
	return front if not _ids.is_empty() else 0.0


func _fill() -> void:
	var shooting := _is_shooting()
	var flash_now := 1.0 if _flash_left > 0.0 else 0.0
	var shot_clock := _clock * SHOTS_PER_SECOND
	var kick_scale := 1.0 / (KICK_SECONDS * SHOTS_PER_SECOND)
	for i in _ids.size():
		var id := _ids[i]
		var slot := _slots[id]
		_x[i] = _squad_x + slot.x
		_z[i] = slot.y - _front
		_flash[i] = flash_now
		var cadence := 1.0 + (fposmod(id * CADENCE_STEP, 1.0) - 0.5) * 2.0 * CADENCE_SPREAD
		_phase[i] = fposmod(_stride * cadence + id * PHASE_STEP, 1.0)
		var since_shot := fposmod(shot_clock + id * SHOT_STEP, 1.0)
		_kick[i] = exp(-since_shot * kick_scale) if shooting else 0.0


func _draw() -> void:
	var n := _ids.size()
	var show_new := model == Model.NEW
	_new.visible = show_new
	_old.visible = not show_new
	if show_new:
		_new.draw(n, _x, _z, _flash, _phase, _run, _kick, model_scale)
	else:
		_old.draw(n, _x, _z, _x, _z, 1.0, _flash)
	_shadows.visible = shadow
	if shadow:
		for i in n:
			var o := i * 12
			_shadow_buffer[o + 3] = _x[i]
			_shadow_buffer[o + 11] = _z[i] + 0.02
		_shadows.multimesh.buffer = _shadow_buffer
		_shadows.multimesh.visible_instance_count = n


func _follow_camera(delta: float) -> void:
	var rear := 0.0
	var half := 0.0
	for i in _ids.size():
		rear = maxf(rear, _z[i])
		half = maxf(half, absf(_x[i]))
	_camera.follow(rear, half, delta)


func _orbit_camera() -> void:
	var target := Vector3(_squad_x, 0.45, 0.0)
	var yaw := deg_to_rad(orbit.x)
	var eye := target + Vector3(sin(yaw) * orbit.y, orbit.z - 0.45, -cos(yaw) * orbit.y)
	_camera.look_at_from_position(eye, target)


func _make_shadows() -> MultiMeshInstance3D:
	var quad := PlaneMesh.new()
	quad.size = SHADOW_SIZE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = CAPACITY
	mm.visible_instance_count = 0
	mm.mesh = quad
	var node := MultiMeshInstance3D.new()
	node.name = "ContactShadows"
	node.multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = SHADOW_SHADER
	node.material_override = material
	node.custom_aabb = AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))
	_shadow_buffer.resize(CAPACITY * 12)
	for i in CAPACITY:
		var o := i * 12
		_shadow_buffer[o] = 1.0
		_shadow_buffer[o + 5] = 1.0
		_shadow_buffer[o + 10] = 1.0
		# Just above the lane, so the two do not fight for depth.
		_shadow_buffer[o + 7] = 0.012
	return node
