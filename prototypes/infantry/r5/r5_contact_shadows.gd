extends MultiMeshInstance3D
## A soft dark oval under each R5 soldier: one more draw call for the whole army and no real
## shadow pass. Takes the positions and sizes of r5_renderer.gd's draw(), so the shadow of a
## falling soldier shrinks with it. (r5_shadows.gd is the environment's, for props.)

const SHADER := preload("res://prototypes/infantry/shaders/contact_shadow.gdshader")
const STRIDE := 12
## Metres on the ground for a soldier of size 1, and how far behind its feet the oval sits.
const OVAL := Vector2(0.62, 0.52)
const BEHIND := 0.02
## Above the ground, or the two would flicker through each other.
const LIFT := 0.012
const BOUNDS := AABB(Vector3(-20.0, -1.0, -120.0), Vector3(40.0, 2.0, 160.0))

var model_scale: float = 1.0

var _capacity: int = 0
var _buffer := PackedFloat32Array()


func setup(capacity: int, strength: float = 0.38) -> void:
	_capacity = capacity
	var quad := PlaneMesh.new()
	quad.size = OVAL
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	mm.mesh = quad
	multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("strength", strength)
	material_override = material
	custom_aabb = BOUNDS
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_buffer.resize(capacity * STRIDE)
	for i in capacity:
		_buffer[i * STRIDE + 5] = 1.0
		_buffer[i * STRIDE + 7] = LIFT


func draw(n: int, x: PackedFloat32Array, z: PackedFloat32Array, size: PackedFloat32Array) -> void:
	var count := mini(n, _capacity)
	for i in count:
		var o := i * STRIDE
		var s := size[i] * model_scale
		_buffer[o] = s
		_buffer[o + 10] = s
		_buffer[o + 3] = x[i]
		_buffer[o + 11] = z[i] + BEHIND * s
	multimesh.buffer = _buffer
	multimesh.visible_instance_count = count


func buffer() -> PackedFloat32Array:
	return _buffer
