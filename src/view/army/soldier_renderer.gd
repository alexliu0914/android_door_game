class_name SoldierRenderer
extends MultiMeshInstance3D
## Draws every soldier of the army with one draw call (P4-A6.1, ARCHITECTURE.md 6.1): the
## SoldierModel holds the baked clips, assets/infantry/r5/shaders/soldier.gdshader plays them. No
## node and no skeleton per soldier. ArmyView decides what everybody does; this class only turns an
## ArmyFrame into the instance buffer.
##
## Each instance is STRIDE floats: 12 of transform, 4 of colour, 4 of custom data; the engine
## stores the last eight as half floats.
##   colour   one-shot clip: first row, frame, weight (negative: the legs keep running); unit type
##   custom   hit flash, loop phase, recoil, brightness

const SHADER := preload("res://assets/infantry/r5/shaders/soldier.gdshader")
const STRIDE := 20
const COLOR_AT := 12
const CUSTOM_AT := 16
const FADE_SECONDS := 0.14
## Frames a one-shot takes to blend in, and a hit to blend out again.
const ONCE_IN := 1.5
const HIT_OUT := 3.0
## Heights between which the recoil push grows from nothing (the feet) to all of it (arms and up).
const RECOIL_HEIGHTS := Vector2(0.15, 0.6)
## Cloth per unit type (units.json order) until each has a model of its own; the share says how
## much of the blue it replaces.
const COATS: Array[Color] = [
	Color(1.0, 1.0, 1.0, 0.0),
	Color(0.3, 0.82, 0.38, 1.0),
	Color(1.0, 1.0, 1.0, 0.0),
	Color(1.0, 1.0, 1.0, 0.0),
]
## The lane, with room for a soldier leaning or flying. One box for the whole army, so nobody is
## culled alone at the edge of the screen.
const BOUNDS := AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))

## Metres a shot throws the upper body back, on top of the clips: at the game's camera a soldier is
## 60 to 90 pixels tall and the clips' recoil is about one of them.
var recoil: float = 0.0:
	set(metres):
		if metres != recoil:
			recoil = metres
			_material.set_shader_parameter("recoil", metres)

var _model: SoldierModel
var _capacity: int = 0
var _buffer := PackedFloat32Array()
var _material: ShaderMaterial
var _base: int = -1
var _twin: int = -1
var _now: Vector4
var _was: Vector4
var _fade: float = 1.0


## `capacity` counts everybody drawn at once, the fallen included.
func setup(model: SoldierModel, capacity: int) -> void:
	_capacity = capacity
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	multimesh = mm
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material_override = _material
	custom_aabb = BOUNDS
	# Contact shadows ground the soldiers; a second pass over the army would double its cost.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_buffer.resize(capacity * STRIDE)
	_material.set_shader_parameter("recoil_heights", RECOIL_HEIGHTS)
	var shares := PackedFloat32Array()
	for coat in COATS:
		shares.append(coat.a)
	_material.set_shader_parameter("coat_color", PackedColorArray(COATS))
	_material.set_shader_parameter("coat_share", shares)
	set_model(model)
	play(SoldierModel.Clip.IDLE, SoldierModel.Clip.IDLE, true)


## Swaps the level of detail. The clip playing goes on.
func set_model(model: SoldierModel) -> void:
	if model == _model:
		return
	_model = model
	multimesh.mesh = model.mesh
	for key: String in ["bones", "base_map", "normal_map", "orm_map"]:
		_material.set_shader_parameter(key, model.get(key))
	_material.set_shader_parameter("hide_at", model.hide_at)
	_material.set_shader_parameter("hide_column", model.hide_column)
	_material.set_shader_parameter("leg_bones", model.leg_mask)
	_material.set_shader_parameter("head_bone", model.head_bone)


func model() -> SoldierModel:
	return _model


## Plays a looping clip on everybody. `twin` is the same clip at full recoil (the clip itself for
## none), which each soldier's own kick blends in. A change cross-fades; the outgoing clip follows
## the new clip's phase meanwhile. A change during a fade starts from the clip with the larger
## share.
func play(base: SoldierModel.Clip, twin: SoldierModel.Clip, at_once: bool = false) -> void:
	if base == _base and twin == _twin:
		return
	if _fade >= 0.5:
		_was = _now
	_now = _model.clip_pair(base, twin)
	_base = base
	_twin = twin
	_fade = 1.0 if at_once else 0.0
	_material.set_shader_parameter("clip_was", _was)
	_material.set_shader_parameter("clip_now", _now)
	_show_fade()


func clip() -> SoldierModel.Clip:
	return _base as SoldierModel.Clip


## The gun's mouth relative to the feet of a soldier facing straight ahead.
func muzzle(phase: float, kick: float) -> Vector3:
	var at := _model.muzzle(_base as SoldierModel.Clip, _twin as SoldierModel.Clip, phase, kick)
	at.z += recoil * kick * smoothstep(RECOIL_HEIGHTS.x, RECOIL_HEIGHTS.y, at.y)
	return at


## What a soldier turns towards while its flash is above 0.
func set_flash_color(color: Color) -> void:
	_material.set_shader_parameter("flash_color", color)


## Moves the cross-fade on by `delta` seconds of the run, so it stops with everything else.
func advance(delta: float) -> void:
	if _fade < 1.0 and delta > 0.0:
		_fade = minf(_fade + delta / FADE_SECONDS, 1.0)
		_show_fade()


## Draws the frame. `phase` counts cycles of the clip per instance; `flash` is 0..1.
func draw(frame: ArmyFrame, phase: PackedFloat32Array, flash: PackedFloat32Array) -> void:
	var count := mini(frame.count, _capacity)
	var buf := _buffer
	var xs := frame.x
	var zs := frame.z
	var sizes := frame.size
	var kicks := frame.kick
	var kinds := frame.kind
	var since := frame.since
	var turns := frame.turn
	var heights := frame.y
	var hit_seconds := _model.seconds(SoldierModel.Clip.HIT)
	for i in count:
		var o := i * STRIDE
		var s := sizes[i]
		var angle := turns[i]
		var c := s
		var sn := 0.0
		if angle != 0.0:
			c = cos(angle) * s
			sn = sin(angle) * s
		buf[o] = c
		buf[o + 2] = sn
		buf[o + 3] = xs[i]
		buf[o + 5] = s
		buf[o + 7] = heights[i]
		buf[o + 8] = -sn
		buf[o + 10] = c
		buf[o + 11] = zs[i]
		buf[o + COLOR_AT + 3] = kinds[i]
		buf[o + CUSTOM_AT] = flash[i]
		buf[o + CUSTOM_AT + 1] = phase[i]
		buf[o + CUSTOM_AT + 2] = kicks[i]
		buf[o + CUSTOM_AT + 3] = 1.0
		if i >= frame.standing:
			_put_once(o + COLOR_AT, SoldierModel.Clip.DEFEAT, since[i])
		elif since[i] < hit_seconds:
			_put_once(o + COLOR_AT, SoldierModel.Clip.HIT, since[i])
		else:
			buf[o + COLOR_AT + 2] = 0.0
	multimesh.buffer = buf
	multimesh.visible_instance_count = count


## Weight of a one-shot clip so many frames in. A hit gives the pose back at its end, a defeat
## keeps it.
static func once_weight(clip_id: SoldierModel.Clip, frame: float, frames: float) -> float:
	var weight := clampf(frame / ONCE_IN, 0.0, 1.0)
	if clip_id == SoldierModel.Clip.HIT:
		weight = minf(weight, clampf((frames - frame) / HIT_OUT, 0.0, 1.0))
	return weight


func _put_once(at: int, clip_id: SoldierModel.Clip, seconds: float) -> void:
	var frames := float(_model.clip_frames[clip_id])
	var frame := clampf(seconds * SoldierModel.FPS, 0.0, frames)
	var weight := once_weight(clip_id, frame, frames)
	# One that shrinks away without falling (ArmyBodies.fell) keeps the loop.
	if seconds >= ArmyFigures.NEVER:
		weight = 0.0
	_buffer[at] = _model.clip_row[clip_id]
	_buffer[at + 1] = frame
	# A soldier hit while running keeps running: the sign tells the shader to leave the legs.
	_buffer[at + 2] = -weight if clip_id == SoldierModel.Clip.HIT else weight


func _show_fade() -> void:
	_material.set_shader_parameter("fade", smoothstep(0.0, 1.0, _fade))
