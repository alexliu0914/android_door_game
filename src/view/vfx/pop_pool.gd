class_name PopPool
extends MultiMeshInstance3D
## Short-lived effects (muzzle flashes, hit sparks, gate shards, landing pillars) of one mesh in
## one MultiMesh, so hundreds of them cost one draw call and no nodes (CLAUDE.md rule 5). A ring
## of `capacity` slots: a new effect takes the next slot and, when the pool is full, replaces the
## oldest. Each slot moves, scales and fades by itself; view code only calls spawn().
##
## Buffer layout per instance: 12 transform floats, then 4 colour floats (MultiMesh use_colors).

const STRIDE := 16

var _capacity: int = 0
var _gravity: float = 0.0
var _next: int = 0
var _live: int = 0
var _buffer := PackedFloat32Array()
var _pos_x := PackedFloat32Array()
var _pos_y := PackedFloat32Array()
var _pos_z := PackedFloat32Array()
var _vel_x := PackedFloat32Array()
var _vel_y := PackedFloat32Array()
var _vel_z := PackedFloat32Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _size_xz := PackedFloat32Array()
var _size_y := PackedFloat32Array()
var _end_scale := PackedFloat32Array()
var _color := PackedColorArray()
## Per slot, the turn about the vertical (P4-A3): cos and sin of -atan(drift).
var _cos := PackedFloat32Array()
var _sin := PackedFloat32Array()


func setup(mesh_resource: Mesh, material: Material, capacity: int, gravity: float) -> void:
	_capacity = capacity
	_gravity = gravity
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = capacity
	mm.mesh = mesh_resource
	multimesh = mm
	material_override = material
	custom_aabb = AABB(Vector3(-30.0, -5.0, -120.0), Vector3(60.0, 30.0, 160.0))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_buffer.resize(capacity * STRIDE)
	for array: Variant in [_pos_x, _pos_y, _pos_z, _vel_x, _vel_y, _vel_z, _age, _life]:
		array.resize(capacity)
	for array: Variant in [_size_xz, _size_y, _end_scale, _cos, _sin]:
		array.resize(capacity)
	_color.resize(capacity)
	# Every slot starts spent: age past life.
	_age.fill(1.0)
	_life.fill(0.0)
	mm.buffer = _buffer


## How many effects are alive right now.
func live_count() -> int:
	return _live


## size is (width, height) in metres; end_scale is the scale factor reached at the end of life
## (0 shrinks away, above 1 grows). The colour's alpha fades out over the lifetime. drift turns
## the mesh's -z towards (drift, -1) (a muzzle flash along an aimed shot).
func spawn(
	pos: Vector3,
	vel: Vector3,
	life: float,
	size: Vector2,
	end_scale: float,
	color: Color,
	drift: float = 0.0
) -> void:
	var i := _next
	_next = (_next + 1) % _capacity
	_pos_x[i] = pos.x
	_pos_y[i] = pos.y
	_pos_z[i] = pos.z
	_vel_x[i] = vel.x
	_vel_y[i] = vel.y
	_vel_z[i] = vel.z
	_age[i] = 0.0
	_life[i] = life
	_size_xz[i] = size.x
	_size_y[i] = size.y
	_end_scale[i] = end_scale
	_color[i] = color
	_cos[i] = 1.0 / sqrt(1.0 + drift * drift)
	_sin[i] = -drift * _cos[i]


## Moves every live effect sideways, with whatever it belongs to.
func carry(metres: float) -> void:
	if _live == 0 or metres == 0.0:
		return
	for i in _capacity:
		_pos_x[i] += metres


## Advances every live effect by delta and uploads the result.
func update(delta: float) -> void:
	var had_live := _live > 0
	_live = 0
	var buf := _buffer
	for i in _capacity:
		if _age[i] >= _life[i]:
			continue
		_age[i] += delta
		var o := i * STRIDE
		if _age[i] >= _life[i]:
			# Spent: collapse the instance once; later frames skip it.
			buf[o] = 0.0
			buf[o + 2] = 0.0
			buf[o + 5] = 0.0
			buf[o + 8] = 0.0
			buf[o + 10] = 0.0
			continue
		_live += 1
		_write(i, o, delta)
	if _live > 0 or had_live:
		multimesh.buffer = buf


func _write(i: int, o: int, delta: float) -> void:
	var buf := _buffer
	var t := _age[i] / _life[i]
	_vel_y[i] -= _gravity * delta
	_pos_x[i] += _vel_x[i] * delta
	_pos_y[i] = maxf(_pos_y[i] + _vel_y[i] * delta, 0.0)
	_pos_z[i] += _vel_z[i] * delta
	var s := lerpf(1.0, _end_scale[i], t)
	var xz := _size_xz[i] * s
	buf[o] = xz * _cos[i]
	buf[o + 2] = xz * _sin[i]
	buf[o + 3] = _pos_x[i]
	buf[o + 5] = _size_y[i] * s
	buf[o + 7] = _pos_y[i]
	buf[o + 8] = -xz * _sin[i]
	buf[o + 10] = xz * _cos[i]
	buf[o + 11] = _pos_z[i]
	var c := _color[i]
	buf[o + 12] = c.r
	buf[o + 13] = c.g
	buf[o + 14] = c.b
	buf[o + 15] = c.a * (1.0 - t)
