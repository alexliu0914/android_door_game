extends MultiMeshInstance3D
## Draws the R5 army: one draw call for every soldier of one level of detail (P4-A6.0-R5-3).
## The bank holds the clips, shaders/r5_army.gdshader plays them. Use one node per level.
##
## Each instance is 20 floats: 12 of transform, 4 of colour, 4 of custom data; the engine stores
## the last eight as half floats.
##   colour   one-shot clip: first row, frame, weight (negative: the legs keep running), spare
##   custom   hit flash, loop phase, recoil, brightness
## A dying or arriving soldier shrinks or grows through its own `size`; there is no see-through
## fade, because blending or discarding pixels costs a phone much more than it is worth here.
##
## Typical frame: set_clip("RunAim", "RunAimKick") when the army's state changes, then draw(...).

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Textures := preload("res://prototypes/infantry/r5/r5_textures.gd")
const SHADER := preload("res://prototypes/infantry/r5/shaders/r5_army.gdshader")

const STRIDE := 20
const COLOR_AT := 12
const CUSTOM_AT := 16
const FADE_SECONDS := 0.14
## One-shot clips by the number draw() takes.
const ONCE_NONE := 0
const ONCE_HIT := 1
const ONCE_DEFEAT := 2
const ONCE_CLIPS: Array[String] = ["", "Hit", "Defeat"]
## Frames a one-shot takes to blend in, and a hit to blend out again.
const ONCE_IN := 1.5
const HIT_OUT := 3.0
## Heights between which the push grows from nothing (the feet) to all of it (the arms and up).
const RECOIL_FROM := 0.15
const RECOIL_FULL := 0.6
## As in the older prototype: the lane, with room for a soldier leaning or falling. One box for
## the whole army, so nobody is culled alone at the edge of the screen.
const BOUNDS := AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))

## Size of every soldier about its feet, on top of its own `size` in draw().
var model_scale: float = 1.0
## Metres a shot throws the upper body back, on top of the clips: at the game's camera a soldier is
## 60 to 90 pixels tall and the clips' recoil is about one of them. Only drawn; nobody's place
## changes.
var recoil: float = 0.0:
	set(metres):
		if metres != recoil:
			recoil = metres
			set_param("recoil", metres)

## Height above the ground and turn about the upright axis, by the same index as draw()'s arrays,
## for the instances from `lifted_from` on: only bodies thrown by a blow have any.
var lift := PackedFloat32Array()
var turn := PackedFloat32Array()
var lifted_from: int = 0

var _bank: Bank
var _capacity: int = 0
var _buffer := PackedFloat32Array()
var _material: ShaderMaterial
var _half_textures: bool = false
var _now: Vector4
var _was: Vector4
var _base: String = ""
var _kick: String = ""
var _fade: float = 1.0
var _fade_rate: float = 0.0
var _once_row := PackedFloat32Array([0.0, 0.0, 0.0])
var _once_frames := PackedFloat32Array([0.0, 0.0, 0.0])
## Half size textures already made, per bank.
var _halves: Dictionary = {}


## `capacity` counts everybody drawn at once, the falling ones included.
func setup(bank: Bank, capacity: int) -> void:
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
	set_param("recoil_heights", Vector2(RECOIL_FROM, RECOIL_FULL))
	set_bank(bank)


## Swaps the model, for example to another level of detail. The clip playing goes on.
func set_bank(bank: Bank) -> void:
	_bank = bank
	multimesh.mesh = bank.mesh
	for id in range(1, ONCE_CLIPS.size()):
		var info: Dictionary = bank.clips.get(ONCE_CLIPS[id], {"row": 0, "frames": 0})
		_once_row[id] = info["row"]
		_once_frames[id] = info["frames"]
	var hide := PackedVector3Array(bank.hide_at)
	hide.resize(Bank.MAX_HIDEABLE)
	set_param("bones", bank.texture)
	set_param("hide_at", hide)
	set_param("hide_column", bank.columns.size() * Bank.TEXELS_PER_BONE)
	set_param("leg_bones", bank.leg_mask)
	set_param("head_bone", bank.columns.get("head", -1))
	_show_textures()
	var base := _base if not _base.is_empty() else "Idle"
	_base = ""
	set_clip(base, _kick, 0.0)


func set_param(key: String, value: Variant) -> void:
	_material.set_shader_parameter(key, value)


## Plays a looping clip on everybody. `kick` is the same clip at full recoil ("" for none), which
## each soldier's own recoil value blends in. Changing clips cross-fades over `seconds`; the
## outgoing clip follows the new clip's phase meanwhile. A change during a fade starts from the
## clip that has the larger share, so calls should be further apart than the fade.
func set_clip(base: String, kick: String = "", seconds: float = FADE_SECONDS) -> void:
	if base == _base and kick == _kick:
		return
	var next := _clip_pair(base, kick)
	if next.y <= 0.0:
		return
	if _fade >= 0.5:
		_was = _now
	_now = next
	_base = base
	_kick = kick
	_fade = 0.0 if seconds > 0.0 else 1.0
	_fade_rate = 1.0 / seconds if seconds > 0.0 else 0.0
	set_param("clip_was", _was)
	set_param("clip_now", _now)
	set_param("fade", _fade)


func clip() -> String:
	return _base


## Seconds one phase cycle of the playing clip lasts: callers advance a phase by delta / this.
func clip_seconds() -> float:
	return _now.y / Bank.FPS


## Frames of a one-shot clip (ONCE_HIT, ONCE_DEFEAT).
func once_frames(id: int) -> int:
	return int(_once_frames[id])


func _process(delta: float) -> void:
	if _fade < 1.0:
		_fade = minf(_fade + delta * _fade_rate, 1.0)
		set_param("fade", smoothstep(0.0, 1.0, _fade))


## Draws the first `n` entries of each array; the feet stand on y = 0. `phase` counts cycles of
## the clip and may keep growing. `kick` is each soldier's recoil, 1 at the shot. `size` 0 hides
## one. The rest may be left empty: `once` is ONCE_HIT or ONCE_DEFEAT per soldier with the frame
## it has reached (30 a second, may be fractional; a defeat stays on its last frame), and
## `shade` its brightness, 1 being normal.
func draw(
	n: int,
	x: PackedFloat32Array,
	z: PackedFloat32Array,
	flash: PackedFloat32Array,
	phase: PackedFloat32Array,
	kick: PackedFloat32Array,
	size: PackedFloat32Array,
	once := PackedByteArray(),
	once_frame := PackedFloat32Array(),
	shade := PackedFloat32Array()
) -> void:
	var count := mini(n, _capacity)
	var plays_once := once.size() >= count and once_frame.size() >= count
	var shaded := shade.size() >= count
	for i in count:
		var o := i * STRIDE
		var s := size[i] * model_scale
		_buffer[o] = s
		_buffer[o + 2] = 0.0
		_buffer[o + 5] = s
		_buffer[o + 7] = 0.0
		_buffer[o + 8] = 0.0
		_buffer[o + 10] = s
		_buffer[o + 3] = x[i]
		_buffer[o + 11] = z[i]
		_buffer[o + CUSTOM_AT] = flash[i]
		# Half floats: a phase that grew for minutes would step visibly.
		_buffer[o + CUSTOM_AT + 1] = fposmod(phase[i], 1.0)
		_buffer[o + CUSTOM_AT + 2] = kick[i]
		_buffer[o + CUSTOM_AT + 3] = shade[i] if shaded else 1.0
		if plays_once:
			_put_once(o + COLOR_AT, once[i], once_frame[i])
		else:
			_buffer[o + COLOR_AT + 2] = 0.0
	for i in range(lifted_from, mini(count, lift.size())):
		_lift(i * STRIDE, size[i] * model_scale, lift[i], turn[i])
	multimesh.buffer = _buffer
	multimesh.visible_instance_count = count


## How far a shot moves a point at height `y` towards the rear, as the shader does it.
func recoil_at(y: float, kick: float) -> float:
	return recoil * kick * smoothstep(RECOIL_FROM, RECOIL_FULL, y)


## Weight of a one-shot clip at a frame. A hit gives the pose back at its end, a defeat keeps it.
func once_weight(id: int, frame: float) -> float:
	if id == ONCE_NONE or _once_frames[id] <= 0.0:
		return 0.0
	var weight := clampf(frame / ONCE_IN, 0.0, 1.0)
	if id == ONCE_HIT:
		weight = minf(weight, clampf((_once_frames[id] - frame) / HIT_OUT, 0.0, 1.0))
	return weight


## The buffer handed to the MultiMesh last, for tests.
func buffer() -> PackedFloat32Array:
	return _buffer


## Off freezes everybody on the first frame of the clip, without recoil and one-shot clips.
func set_animated(on: bool) -> void:
	set_param("animate", on)


## Off shows only whole frames of the clips, which reads half as many texels.
func set_frame_blending(on: bool) -> void:
	set_param("between_frames", on)


func set_normal_map(on: bool) -> void:
	set_param("use_normal_map", on)


func set_half_textures(on: bool) -> void:
	_half_textures = on
	_show_textures()


## What this level of detail costs: counts per soldier, and bytes on the graphics chip.
func stats() -> Dictionary:
	var maps := 0
	for map in _textures():
		maps += Textures.bytes(map)
	return {
		"vertices": _bank.vertices,
		"triangles": _bank.triangles,
		"bones": _bank.columns.size(),
		"rows": _bank.rows,
		"bone_texture_bytes": _bank.texture_bytes(),
		"texture_bytes": maps,
		"texture_size": 0 if _bank.base_color == null else _textures()[0].get_width(),
	}


func _lift(at: int, size: float, height: float, angle: float) -> void:
	var c := cos(angle) * size
	var s := sin(angle) * size
	_buffer[at] = c
	_buffer[at + 2] = s
	_buffer[at + 7] = height
	_buffer[at + 8] = -s
	_buffer[at + 10] = c


func _put_once(at: int, id: int, frame: float) -> void:
	var weight := once_weight(id, frame)
	_buffer[at] = _once_row[id]
	_buffer[at + 1] = clampf(frame, 0.0, _once_frames[id])
	# A soldier hit while running keeps running: the sign tells the shader to leave the legs.
	_buffer[at + 2] = -weight if id == ONCE_HIT else weight


## First row and frames of a clip, then of its full recoil twin.
func _clip_pair(base: String, kick: String) -> Vector4:
	for wanted: String in [base, kick]:
		if not wanted.is_empty() and not _bank.clips.has(wanted):
			push_error("R5 clip %s does not exist" % wanted)
			return Vector4.ZERO
	var a: Dictionary = _bank.clips[base]
	var b: Dictionary = _bank.clips[kick] if not kick.is_empty() else a
	return Vector4(a["row"], a["frames"], b["row"], b["frames"])


func _textures() -> Array[Texture2D]:
	var full: Array[Texture2D] = [_bank.base_color, _bank.normal, _bank.orm]
	if not _half_textures:
		return full
	if not _halves.has(_bank):
		var made: Array[Texture2D] = []
		for map in full:
			made.append(Textures.half(map))
		_halves[_bank] = made
	return _halves[_bank]


func _show_textures() -> void:
	var maps := _textures()
	set_param("base_map", maps[0])
	set_param("normal_map", maps[1])
	set_param("orm_map", maps[2])
