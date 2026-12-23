extends MultiMeshInstance3D
## Soft contact shadows on the ground, one oval each, in one MultiMesh (P4-A6.0-R5-3).

const SHADER := preload("res://prototypes/infantry/r5/shaders/env_shadow.gdshader")
const STRIDE := 12
## A soldier's oval at scale 1, and where its middle lies: the sun stands behind the camera's
## right shoulder, so shadows fall to the left and up the lane.
const SIZE := Vector2(0.86, 0.72)
const OFFSET := Vector2(-0.10, -0.03)
## Just above the road; marks and warnings lie higher.
const HEIGHT := 0.012

var _buffer := PackedFloat32Array()
var _capacity: int = 0


func setup(capacity: int) -> void:
	_capacity = capacity
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	mm.mesh = quad
	multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-20.0, -1.0, -120.0), Vector3(40.0, 3.0, 160.0))
	_buffer.resize(capacity * STRIDE)
	for i in capacity:
		var o := i * STRIDE
		_buffer[o + 5] = 1.0
		_buffer[o + 7] = HEIGHT


## Every shadow the same size, for the army.
func draw(n: int, x: PackedFloat32Array, z: PackedFloat32Array, size: float) -> void:
	for i in mini(n, _capacity):
		put(i, x[i], z[i], SIZE * size, OFFSET * size)
	flush(n)


## One shadow, for things of different sizes; end with flush().
func put(i: int, x: float, z: float, size: Vector2, offset: Vector2) -> void:
	var o := i * STRIDE
	_buffer[o] = size.x
	_buffer[o + 10] = size.y
	_buffer[o + 3] = x + offset.x
	_buffer[o + 11] = z + offset.y


func flush(n: int) -> void:
	multimesh.buffer = _buffer
	multimesh.visible_instance_count = mini(n, _capacity)


func clear() -> void:
	multimesh.visible_instance_count = 0
