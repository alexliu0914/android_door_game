extends Node3D
## Bullets in flight and muzzle flashes (P4-A6.0-R5-3). The caller says where a muzzle is when it
## fires; everything after that follows from the time alone. Size, colours, speed, range, opacity
## and the cap of drawn bullets are the game's (EntityRenderer, BattleView, units.json). They start
## at the muzzle and sink to the game's low flight height, so they leave the gun and still pass
## under the enemies' heads. No damage, no targets: `reach` tells a bullet where to end.

const TRACER_SHADER := preload("res://prototypes/infantry/r5/shaders/env_tracer.gdshader")
const BULLET_SHADER := preload("res://assets/shaders/bullet.gdshader")
const CAPACITY := ProjectileStore.CAPACITY
const STRIDE := 16
## As BattleView draws them.
const SIZE := Vector3(0.07, 0.07, 0.45)
const FLIGHT_HEIGHT := 0.3
## Metres over which a bullet sinks from the muzzle to its flight height.
const SINK := 5.0
## The streak: the same width, with a tail behind the bullet's own length.
const TAIL := 1.15
const STREAK_OPACITY := 0.85
## The game's flash is a cube wider than a soldier's head; the soft island look takes a smaller one.
const FLASH_SIZE := 0.42
const STREAK_FLASH_SIZE := 0.24

var live: int = 0

var _mm: MultiMesh
var _muzzles: PopPool
var _muzzles_now: int = 0
var _speed: float = 30.0
var _range: float = 18.0
var _next_id: int = 0
var _flash_size: float = FLASH_SIZE
var _buffer := PackedFloat32Array()
var _from_x := PackedFloat32Array()
var _from_y := PackedFloat32Array()
var _from_z := PackedFloat32Array()
var _drift := PackedFloat32Array()
var _flown := PackedFloat32Array()
var _reach := PackedFloat32Array()
var _look := PackedInt32Array()
var _id := PackedInt32Array()


func setup(unit: UnitDef, streaks: bool) -> void:
	_speed = unit.projectile_speed
	_range = unit.attack_range
	_flash_size = STREAK_FLASH_SIZE if streaks else FLASH_SIZE
	for array: Variant in [_from_x, _from_y, _from_z, _drift, _flown, _reach, _look, _id]:
		array.resize(CAPACITY)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.instance_count = CAPACITY
	_mm.visible_instance_count = 0
	_mm.mesh = _streak() if streaks else _box(SIZE)
	var material := ShaderMaterial.new()
	material.shader = TRACER_SHADER if streaks else BULLET_SHADER
	var opacity := STREAK_OPACITY if streaks else BattleView.BULLET_OPACITY
	material.set_shader_parameter("opacity", opacity)
	var node := MultiMeshInstance3D.new()
	node.name = "Shots"
	node.multimesh = _mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))
	add_child(node)
	_buffer.resize(CAPACITY * STRIDE)
	_make_muzzles()


## One shot from `muzzle` along (drift, -1). `look` is the weapon tier's (EntityRenderer.LOOK_*);
## `reach` cuts the flight short, below 0 it flies the rifle's range.
func fire(muzzle: Vector3, drift: float = 0.0, look: int = 0, reach: float = -1.0) -> void:
	if _muzzles_now < BattleVfx.MUZZLE_PER_FRAME:
		_muzzles_now += 1
		var size := Vector2.ONE * _flash_size
		var color := BattleVfx.MUZZLE_COLOR
		_muzzles.spawn(muzzle, Vector3.ZERO, BattleVfx.MUZZLE_LIFE, size, 0.25, color, drift)
	if live >= CAPACITY:
		return
	var i := live
	live += 1
	_from_x[i] = muzzle.x
	_from_y[i] = muzzle.y
	_from_z[i] = muzzle.z
	_drift[i] = drift
	_flown[i] = 0.0
	_reach[i] = minf(reach, _range) if reach >= 0.0 else _range
	_look[i] = clampi(look, 0, EntityRenderer.LOOK_WIDTH.size() - 1)
	_id[i] = _next_id
	_next_id = (_next_id + 1) % (1 << 30)


## Every shot of one frame: a muzzle per entry.
func fire_all(muzzles: PackedVector3Array, look: int = 0) -> void:
	for at in muzzles:
		fire(at, 0.0, look)


func advance(delta: float) -> void:
	_muzzles_now = 0
	_muzzles.update(delta)
	# An idle pool would still cost its draw call.
	_muzzles.visible = _muzzles.live_count() > 0
	var kept := 0
	for i in live:
		var flown := _flown[i] + _speed * delta
		if flown >= _reach[i]:
			continue
		_from_x[kept] = _from_x[i]
		_from_y[kept] = _from_y[i]
		_from_z[kept] = _from_z[i]
		_drift[kept] = _drift[i]
		_reach[kept] = _reach[i]
		_look[kept] = _look[i]
		_id[kept] = _id[i]
		_flown[kept] = flown
		kept += 1
	live = kept
	_draw()


func clear() -> void:
	live = 0
	_muzzles.update(1000.0)
	_draw()


## How many bullets the last frame drew.
func drawn() -> int:
	return _mm.visible_instance_count


## Where bullet `i` is now, for tests.
func bullet_at(i: int) -> Vector3:
	var turn := 1.0 / sqrt(1.0 + _drift[i] * _drift[i])
	var y := lerpf(_from_y[i], FLIGHT_HEIGHT, clampf(_flown[i] / SINK, 0.0, 1.0))
	return Vector3(_from_x[i] + _drift[i] * turn * _flown[i], y, _from_z[i] - turn * _flown[i])


## Past the game's cap only every k-th bullet is drawn, chosen by its number and not its place in
## the list, so a bullet that is drawn stays drawn while others end.
func _draw() -> void:
	var step := maxi(ceili(float(live) / BattleView.BULLETS_SHOWN), 1)
	var n := 0
	for i in live:
		if _id[i] % step != 0 or n >= BattleView.BULLETS_SHOWN:
			continue
		var o := n * STRIDE
		var at := bullet_at(i)
		var look := _look[i]
		# Turned to face along (drift, -1), like the game's slanted bullets.
		var c := 1.0 / sqrt(1.0 + _drift[i] * _drift[i])
		var s := -_drift[i] * c
		var wide := EntityRenderer.LOOK_WIDTH[look]
		var long := EntityRenderer.LOOK_LENGTH[look]
		_buffer[o] = wide * c
		_buffer[o + 2] = long * s
		_buffer[o + 5] = wide
		_buffer[o + 8] = -wide * s
		_buffer[o + 10] = long * c
		_buffer[o + 3] = at.x
		_buffer[o + 7] = at.y
		_buffer[o + 11] = at.z
		var color := EntityRenderer.LOOK_COLORS[look]
		_buffer[o + 13] = color.r
		_buffer[o + 14] = color.g
		_buffer[o + 15] = color.b
		n += 1
	_mm.buffer = _buffer
	_mm.visible_instance_count = n


## Muzzle flashes as view/vfx/battle_vfx.gd makes them, but at the point the caller gives.
func _make_muzzles() -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.vertex_color_use_as_albedo = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_muzzles = PopPool.new()
	_muzzles.name = "Muzzles"
	_muzzles.setup(_box(Vector3(1.0, 1.0, 1.8)), glow, BattleVfx.MUZZLE_CAPACITY, 0.0)
	add_child(_muzzles)


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


## Two crossed ribbons, widest just behind the tip, seen from above as one streak. UV.y runs from
## the tip (0) to the tail's end (1).
static func _streak() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := SIZE.z * 0.5
	var rows: Array[Vector2] = [
		Vector2(0.012, -half),
		Vector2(0.045, -half + 0.12),
		Vector2(0.035, half),
		Vector2(0.008, half + TAIL)
	]
	var length := SIZE.z + TAIL
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP]:
		for k in rows.size() - 1:
			var a := rows[k]
			var b := rows[k + 1]
			for corner: Vector2 in [
				Vector2(-a.x, a.y),
				Vector2(a.x, a.y),
				Vector2(b.x, b.y),
				Vector2(-a.x, a.y),
				Vector2(b.x, b.y),
				Vector2(-b.x, b.y)
			]:
				st.set_uv(Vector2(0.5, (corner.y + half) / length))
				st.add_vertex(axis * corner.x + Vector3(0.0, 0.0, corner.y))
	return st.commit()
