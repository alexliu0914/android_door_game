extends MultiMeshInstance3D
## Draws the prototype infantry with one MultiMesh (P4-A6.0). Each instance is 20 floats: 12 of
## transform, 4 of instance colour and 4 of custom data. The game's view/entity_renderer.gd uses
## 16 (no instance colour), but a MultiMesh without instance colours hands the shader garbage in
## COLOR, and the soldier's colours are vertex colours; with instance colours on, COLOR is the
## vertex colour times the instance colour, which stays white here. The custom data is the hit
## flash, as in the game, then the step phase, the run amount and the recoil that the vertex
## shader animates with. R1 and R2 share this layout and differ in mesh and shader.

const STRIDE := 20
const COLOR_AT := 12
const CUSTOM_AT := 16
## Soldiers stand on the lane (9 m wide, drawn to 120 m ahead) and never leave it; the margin
## covers a model at full size leaning, kicking and swaying. One box for the whole army, so no
## soldier is culled on its own at the edge of the screen.
const BOUNDS := AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))

var _buffer := PackedFloat32Array()
var _capacity: int = 0
var _materials: Array[ShaderMaterial] = []


## One material per shader; `params` are set on all of them. The first one is shown.
func setup(mesh_resource: Mesh, capacity: int, shaders: Array[Shader], params: Dictionary) -> void:
	_capacity = capacity
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	mm.mesh = mesh_resource
	multimesh = mm
	for shader in shaders:
		var material := ShaderMaterial.new()
		material.shader = shader
		_materials.append(material)
	for key: String in params:
		set_param(key, params[key])
	# One material for the whole soldier: the GLB's own material is not used, the colours come
	# from the vertices.
	material_override = _materials[0]
	custom_aabb = BOUNDS
	_buffer.resize(capacity * STRIDE)
	for i in capacity:
		var o := i * STRIDE
		_buffer[o] = 1.0
		_buffer[o + 5] = 1.0
		_buffer[o + 10] = 1.0
		for c in 4:
			_buffer[o + COLOR_AT + c] = 1.0


func set_model(mesh_resource: Mesh) -> void:
	if multimesh.mesh != mesh_resource:
		multimesh.mesh = mesh_resource


func use_material(index: int) -> void:
	material_override = _materials[index]


func set_param(key: String, value: Variant) -> void:
	for material in _materials:
		material.set_shader_parameter(key, value)


func set_animated(on: bool) -> void:
	set_param("animate", on)


## The buffer handed to the MultiMesh last, for tests.
func buffer() -> PackedFloat32Array:
	return _buffer


## One entry per soldier in every array; the feet stand on y = 0. `scale` sizes the whole model
## about its feet, for judging how tall a soldier should be in the formation.
func draw(
	n: int,
	x: PackedFloat32Array,
	z: PackedFloat32Array,
	flash: PackedFloat32Array,
	phase: PackedFloat32Array,
	run: float,
	kick: PackedFloat32Array,
	scale: float = 1.0
) -> void:
	var count := mini(n, _capacity)
	var buf := _buffer
	for i in count:
		var o := i * STRIDE
		buf[o] = scale
		buf[o + 5] = scale
		buf[o + 10] = scale
		buf[o + 3] = x[i]
		buf[o + 11] = z[i]
		buf[o + CUSTOM_AT] = flash[i]
		buf[o + CUSTOM_AT + 1] = phase[i]
		buf[o + CUSTOM_AT + 2] = run
		buf[o + CUSTOM_AT + 3] = kick[i]
	multimesh.buffer = buf
	multimesh.visible_instance_count = count
