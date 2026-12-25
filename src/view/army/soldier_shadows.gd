class_name SoldierShadows
extends MultiMeshInstance3D
## A soft dark oval under each soldier (D34): one draw call for the whole army and no real shadow
## pass. Takes its places from the same ArmyFrame as SoldierRenderer.

const SHADER := preload("res://assets/infantry/r5/shaders/soldier_shadow.gdshader")
const STRIDE := 12
const STRENGTH := 0.38
## Metres on the ground for a soldier of size 1, and how far behind its feet the oval sits.
const OVAL := Vector2(0.62, 0.52)
const BEHIND := 0.02
## Above the ground, or the two would flicker through each other.
const LIFT := 0.012

var _capacity: int = 0
var _buffer := PackedFloat32Array()


func setup(capacity: int) -> void:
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
	material.set_shader_parameter("strength", STRENGTH)
	material_override = material
	custom_aabb = SoldierRenderer.BOUNDS
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_buffer.resize(capacity * STRIDE)
	for i in capacity:
		_buffer[i * STRIDE + 5] = 1.0
		_buffer[i * STRIDE + 7] = LIFT


func draw(frame: ArmyFrame) -> void:
	var count := mini(frame.count, _capacity)
	var xs := frame.x
	var zs := frame.z
	var sizes := frame.size
	for i in count:
		var o := i * STRIDE
		var s := sizes[i]
		_buffer[o] = s
		_buffer[o + 10] = s
		_buffer[o + 3] = xs[i]
		_buffer[o + 11] = zs[i] + BEHIND * s
	multimesh.buffer = _buffer
	multimesh.visible_instance_count = count
