class_name EntityRenderer
extends MultiMeshInstance3D
## Draws one kind of sim entity with a single MultiMesh (CLAUDE.md rule 5). Each frame the
## positions are interpolated between the last two sim steps and written straight into the
## instance buffer: 12 floats of transform (basis rows + origin) and 4 of custom data, whose
## first value is the hit flash read by assets/shaders/unit_flash.gdshader.

const STRIDE := 16
## Largest scale of a merged bullet, so a huge volley stays a bullet and not a wall.
const MAX_HEAVY := 3.0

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


func set_flash_color(color: Color) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("flash_color", color)


## flash and counts may be empty, meaning no instance flashes and none is heavy. counts is how
## many shots an instance stands for: a merged bullet is drawn thicker and longer by sqrt(count).
func draw(
	n: int,
	x: PackedFloat32Array,
	z: PackedFloat32Array,
	px: PackedFloat32Array,
	pz: PackedFloat32Array,
	alpha: float,
	flash: PackedFloat32Array,
	counts: PackedInt32Array = PackedInt32Array()
) -> void:
	var count := mini(n, _capacity)
	var buf := _buffer
	var has_flash := not flash.is_empty()
	var has_counts := not counts.is_empty()
	var y := _height
	for i in count:
		var o := i * STRIDE
		buf[o + 3] = lerpf(px[i], x[i], alpha)
		buf[o + 7] = y
		buf[o + 11] = lerpf(pz[i], z[i], alpha)
		buf[o + 12] = flash[i] if has_flash else 0.0
		if has_counts:
			var heavy := clampf(sqrt(float(counts[i])), 1.0, MAX_HEAVY)
			buf[o] = heavy
			buf[o + 5] = heavy
			buf[o + 10] = 1.0 + (heavy - 1.0) * 0.8
	multimesh.buffer = buf
	multimesh.visible_instance_count = count
