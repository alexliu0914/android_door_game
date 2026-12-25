extends Node3D
## The P4-A6.0 preview stage: an army of prototype infantry standing in the game's own round
## formation, under the game's camera and light, with no sim behind it. Everything a soldier
## shows (its slot, step phase, shot timing) comes from its stable id alone, so adding or removing
## soldiers never makes the others jump, and no sim RNG is touched.
## R2 (the second art round) and R1 are drawn by the same renderer script with their own mesh
## and shader; the block is the game's v0.1.7 soldier.

enum Model { R2, R1, BLOCK }
enum Anim { IDLE, RUN, SHOOT, RUN_SHOOT }
## A: the game's light. B: a wrapped sun and a sky fill. C: B with baked occlusion, a helmet
## highlight and contact shadows. B and C change the R2 shader only; the scene's light stays.
enum Lighting { A, B, C }
enum View { GAME, FRONT, SIDE, BACK }

const BlockSoldier := preload("res://prototypes/infantry/block_soldier.gd")
const Models := preload("res://prototypes/infantry/infantry_models.gd")
const InfantryRenderer := preload("res://prototypes/infantry/infantry_renderer.gd")
const R1_SHADER := preload("res://prototypes/infantry/shaders/infantry_proto.gdshader")
const R2_SHADER := preload("res://prototypes/infantry/shaders/infantry_r2.gdshader")
const R2_SOFT_SHADER := preload("res://prototypes/infantry/shaders/infantry_r2_soft.gdshader")
const SHADOW_SHADER := preload("res://prototypes/infantry/shaders/contact_shadow.gdshader")
const CAPACITY := SoldierStore.CAPACITY
## Step cycles (a left and a right step) per second.
const RUN_CADENCE := 2.3
const IDLE_CADENCE := 0.3
## How much one soldier's cadence may differ from the average, so the army drifts out of step.
const CADENCE_SPREAD := 0.05
const SHOTS_PER_SECOND := 3.0
const KICK_SECONDS := 0.08
const FLASH_SECONDS := 0.12
const AIM_SECONDS := 0.18
const SWAY_METRES := 2.4
const SWAY_SECONDS := 5.0
const SHADOW_SIZE := Vector2(0.62, 0.52)
const VIEW_DEGREES: Array[float] = [0.0, 0.0, 90.0, 180.0]
## Irrational steps give every id its own well spread phase without any random numbers.
const PHASE_STEP := 0.6180339887
const CADENCE_STEP := 0.7548776662
const SHOT_STEP := 0.5698402910

var model: Model = Model.R2
## 0 Lite, 1 Standard, 2 High. R2 has no High and shows Standard for it.
var quality: int = 1
## R2 Standard with the helmet stripe 15% narrower.
var narrow_stripe: bool = false
var anim: Anim = Anim.IDLE
var lighting: Lighting = Lighting.A
var shadow: bool = false
var sway: bool = false
var closeup: bool = false
## Close-up camera: degrees about the soldier (0 looks at its face), metres away, metres up.
var orbit := Vector3(0.0, 2.3, 0.75)
## Degrees per second the close-up camera circles the soldier.
var orbit_speed: float = 0.0
## Size of the R1 and R2 models about their feet. Slots, spacing and the camera stay the
## game's: a smaller soldier hides less of the one in front of it.
var model_scale: float = 1.0
## -1 follows the animation (aiming while shooting); 0 holds the carry pose, 1 the aim pose.
var pose: float = -1.0
## Microseconds the last frame spent filling the instance buffers.
var fill_usec: int = 0

var _models: Models
var _slots := PackedVector2Array()
var _alive := PackedByteArray()
var _ids := PackedInt32Array()
var _r1: InfantryRenderer
var _r2: InfantryRenderer
var _block: EntityRenderer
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
var _aim: float = 0.0
var _aim_sent: float = -1.0
var _front: float = 0.0
var _squad_x: float = 0.0
var _flash_left: float = 0.0

@onready var _camera: BattleCamera = $Camera3D
@onready var _lane: MeshInstance3D = $Lane


func _ready() -> void:
	var battle := DataRegistry.load_dir().battle
	(_lane.mesh as PlaneMesh).size.x = battle.lane_width
	_slots = Formation.hex_points(battle.formation_spacing, CAPACITY)
	_models = Models.new()
	_r1 = InfantryRenderer.new()
	_r1.name = "InfantryR1"
	add_child(_r1)
	_r1.setup(_models.r1[quality], CAPACITY, [R1_SHADER], {"waist_y": _models.stats["waist_y"]})
	_r2 = InfantryRenderer.new()
	_r2.name = "InfantryR2"
	add_child(_r2)
	var shaders: Array[Shader] = [R2_SHADER, R2_SOFT_SHADER]
	_r2.setup(_models.r2_mesh(quality, false), CAPACITY, shaders, _models.r2_shader_params())
	_block = EntityRenderer.new()
	_block.name = "OldSoldiers"
	add_child(_block)
	# The soldier of v0.1.7, set up exactly as view/battle_view.gd does.
	_block.setup(BlockSoldier.build(), Color(0.2, 0.55, 0.95), CAPACITY, 0.45, false)
	(_block.material_override as ShaderMaterial).set_shader_parameter("vertex_shade", true)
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


func models() -> Models:
	return _models


## The mesh every soldier is drawn with now.
func current_mesh() -> Mesh:
	match model:
		Model.R2:
			return _models.r2_mesh(quality, narrow_stripe)
		Model.R1:
			return _models.r1[quality]
	return _block.multimesh.mesh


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
	quality = clampi(index, 0, Models.R1_QUALITIES.size() - 1)


func set_animated(on: bool) -> void:
	_r1.set_animated(on)
	_r2.set_animated(on)


## Lighting C brings its contact shadows; A and B start without. `shadow` can be set after.
func set_lighting(index: int) -> void:
	lighting = index as Lighting
	shadow = lighting == Lighting.C
	_r2.use_material(0 if lighting == Lighting.A else 1)
	var full := 1.0 if lighting == Lighting.C else 0.0
	_r2.set_param("ao_strength", full)
	_r2.set_param("gloss_strength", full)


func set_view(index: int) -> void:
	closeup = index != View.GAME
	orbit.x = VIEW_DEGREES[index]


## Whole-squad flash, as after a gate; `seconds` 0 uses the default length.
func flash(seconds: float = 0.0) -> void:
	_flash_left = seconds if seconds > 0.0 else FLASH_SECONDS


## Jumps every eased value to its target, so a capture does not show a transition.
func snap() -> void:
	_run = 1.0 if _is_running() else 0.0
	_aim = _aim_target()
	_front = _front_of_formation()
	# The camera frames the positions of this count, not the ones drawn last frame.
	_fill()
	_camera.reset()
	for i in 120:
		_follow_camera(1.0 / 30.0)


func _process(delta: float) -> void:
	_clock += delta
	_run = move_toward(_run, 1.0 if _is_running() else 0.0, delta * 4.0)
	_aim = move_toward(_aim, _aim_target(), delta / AIM_SECONDS)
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


func _aim_target() -> float:
	if pose >= 0.0:
		return pose
	return 1.0 if _is_shooting() else 0.0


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
	_r2.visible = model == Model.R2
	_r1.visible = model == Model.R1
	_block.visible = model == Model.BLOCK
	match model:
		Model.R2:
			_r2.set_model(current_mesh())
			if not is_equal_approx(_aim, _aim_sent):
				_aim_sent = _aim
				_r2.set_param("aim", _aim)
			_r2.draw(n, _x, _z, _flash, _phase, _run, _kick, model_scale)
		Model.R1:
			_r1.set_model(current_mesh())
			_r1.draw(n, _x, _z, _flash, _phase, _run, _kick, model_scale)
		Model.BLOCK:
			_block.draw(n, _x, _z, _x, _z, 1.0, _flash)
	_shadows.visible = shadow
	if shadow:
		_draw_shadows(n, 1.0 if model == Model.BLOCK else model_scale)


func _draw_shadows(n: int, size: float) -> void:
	for i in n:
		var o := i * 12
		_shadow_buffer[o] = size
		_shadow_buffer[o + 10] = size
		_shadow_buffer[o + 3] = _x[i]
		_shadow_buffer[o + 11] = _z[i] + 0.02 * size
	_shadows.multimesh.buffer = _shadow_buffer
	_shadows.multimesh.visible_instance_count = n


func _follow_camera(delta: float) -> void:
	var rear := 0.0
	var half := 0.0
	for i in _ids.size():
		rear = maxf(rear, _z[i])
		half = maxf(half, absf(_x[i]))
	_camera.follow(_ids.size(), Vector2(half, rear), delta)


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
	node.custom_aabb = InfantryRenderer.BOUNDS
	_shadow_buffer.resize(CAPACITY * 12)
	for i in CAPACITY:
		var o := i * 12
		_shadow_buffer[o] = 1.0
		_shadow_buffer[o + 5] = 1.0
		_shadow_buffer[o + 10] = 1.0
		# Just above the lane, so the two do not fight for depth.
		_shadow_buffer[o + 7] = 0.012
	return node
