class_name EntityRenderer
extends MultiMeshInstance3D
## Draws one kind of sim entity with a single MultiMesh (CLAUDE.md rule 5). Each frame the
## positions are interpolated between the last two sim steps and written straight into the
## instance buffer: 12 floats of transform (basis rows + origin) and 4 of custom data, whose
## first value is the hit flash read by assets/shaders/unit_flash.gdshader; the other three are
## the instance colour, which the shader uses only when set_custom_tint(true) (bullet looks).

const STRIDE := 16
## Largest scale of a merged bullet, so a huge volley stays a bullet and not a wall.
const MAX_HEAVY := 2.0
## Bullet looks by weapon tier (P3-14, battle.json weapon_tiers.look): 0 a small orange bullet,
## 1 a brighter, longer orange-yellow one, 2 a cyan streak, 3 a longer blue beam. Width and length
## multiply the mesh. Kept narrow (D24): at 2.6 x width and 5 x length, a full army's beams merged
## into one blue sheet that hid the enemies, gate numbers and the boss.
const LOOK_WIDTH: Array[float] = [1.0, 1.15, 1.3, 1.5]
const LOOK_LENGTH: Array[float] = [1.0, 1.5, 2.2, 3.0]
const LOOK_COLORS: Array[Color] = [
	Color(1.0, 0.55, 0.12),
	Color(1.0, 0.82, 0.28),
	Color(0.3, 0.88, 1.0),
	Color(0.35, 0.6, 1.0),
]

## Most instances drawn; above it every k-th entity is drawn so there are gaps between streaks.
## 0 draws all. Presentation only: the sim's bullets and damage are untouched.
var max_visible: int = 0
## Per entity, set before draw() (P4-A3): turns each instance about the vertical to face along
## (drift, -1), a slanted bullet's flight or a soldier's aim. Empty keeps them all facing -z.
var drifts := PackedFloat32Array()

var _buffer := PackedFloat32Array()
var _capacity: int = 0
var _height: float = 0.0


func setup(mesh_resource: Mesh, color: Color, capacity: int, height: float, glow: bool) -> void:
	_capacity = capacity
	_height = height
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	mm.mesh = mesh_resource
	multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/shaders/unit_flash.gdshader")
	material.set_shader_parameter("albedo", color)
	material.set_shader_parameter("unshaded", glow)
	material_override = material
	# Units roam the whole lane; a fixed generous box avoids recomputing it from the buffer.
	custom_aabb = AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))
	_buffer.resize(capacity * STRIDE)
	for i in capacity:
		var o := i * STRIDE
		_buffer[o] = 1.0
		_buffer[o + 5] = 1.0
		_buffer[o + 10] = 1.0
		_buffer[o + 13] = color.r
		_buffer[o + 14] = color.g
		_buffer[o + 15] = color.b


func set_flash_color(color: Color) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("flash_color", color)


## Colour each instance by the colour in its custom data instead of the material's albedo.
func set_custom_tint(on: bool) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("custom_tint", on)


## Darken parts of the mesh by its vertex colours (the soldier's barrel, SoldierMesh).
func set_vertex_shade(on: bool) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("vertex_shade", on)


## Draws with the translucent bullet shader (colour from custom data) instead of the unit one.
func set_translucent(opacity: float) -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/shaders/bullet.gdshader")
	material.set_shader_parameter("opacity", opacity)
	material_override = material


## flash, counts and looks may be empty, meaning no instance flashes, none is heavy and all keep
## the base look. counts is how many shots an instance stands for: a merged bullet is drawn
## thicker and longer by sqrt(count). looks is each bullet's look (LOOK_*). Past max_visible only
## every k-th entity is drawn (instance j is entity j x k). scales (P4-A2) shrinks each instance
## about the ground (a refilled soldier growing back); empty keeps them all at 1. The drifts
## member turns the instances (P4-A3).
func draw(
	n: int,
	x: PackedFloat32Array,
	z: PackedFloat32Array,
	px: PackedFloat32Array,
	pz: PackedFloat32Array,
	alpha: float,
	flash: PackedFloat32Array,
	counts: PackedInt32Array = PackedInt32Array(),
	looks: PackedInt32Array = PackedInt32Array(),
	scales: PackedFloat32Array = PackedFloat32Array()
) -> void:
	var step := 1
	if max_visible > 0 and n > max_visible:
		step = ceili(float(n) / float(max_visible))
	var count := mini(ceili(float(n) / float(step)), _capacity)
	var buf := _buffer
	var has_flash := not flash.is_empty()
	var has_drifts := not drifts.is_empty()
	var shaped := not (counts.is_empty() and looks.is_empty() and scales.is_empty()) or has_drifts
	var y := _height
	for slot in count:
		var i := slot * step
		var o := slot * STRIDE
		buf[o + 3] = lerpf(px[i], x[i], alpha)
		buf[o + 7] = y
		buf[o + 11] = lerpf(pz[i], z[i], alpha)
		buf[o + 12] = flash[i] if has_flash else 0.0
		if shaped:
			_shape(buf, o, i, counts, looks, scales)
			_turn(buf, o, drifts[i] if has_drifts else 0.0)
	multimesh.buffer = buf
	multimesh.visible_instance_count = count


## Scale and colour of instance o (entity i): its refill scale, then a bullet's weight and look.
## Leaves the unturned scales on the basis diagonal for _turn.
func _shape(
	buf: PackedFloat32Array,
	o: int,
	i: int,
	counts: PackedInt32Array,
	looks: PackedInt32Array,
	scales: PackedFloat32Array
) -> void:
	var sc := scales[i] if not scales.is_empty() else 1.0
	buf[o] = sc
	buf[o + 5] = sc
	buf[o + 10] = sc
	buf[o + 7] = _height * sc
	if counts.is_empty() and looks.is_empty():
		return
	var heavy := clampf(sqrt(float(counts[i])), 1.0, MAX_HEAVY) if not counts.is_empty() else 1.0
	var look := clampi(looks[i], 0, LOOK_WIDTH.size() - 1) if not looks.is_empty() else 0
	var wide := heavy * LOOK_WIDTH[look]
	buf[o] = wide
	buf[o + 5] = wide
	buf[o + 10] = (1.0 + (heavy - 1.0) * 0.8) * LOOK_LENGTH[look]
	if not looks.is_empty():
		var c := LOOK_COLORS[look]
		buf[o + 13] = c.r
		buf[o + 14] = c.g
		buf[o + 15] = c.b


## Turns instance o's basis, whose diagonal _shape has just set to its scales, about the vertical
## so that its -z points along (drift, -1). Rotation by a = -atan(drift) about y:
## cos a = 1 / sqrt(1 + drift^2), sin a = -drift cos a.
static func _turn(buf: PackedFloat32Array, o: int, drift: float) -> void:
	var c := 1.0 / sqrt(1.0 + drift * drift)
	var sn := -drift * c
	var sx := buf[o]
	var sz := buf[o + 10]
	buf[o] = sx * c
	buf[o + 2] = sz * sn
	buf[o + 8] = -sx * sn
	buf[o + 10] = sz * c
