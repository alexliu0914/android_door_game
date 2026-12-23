extends Node3D
## 碰撞顯示: where the real soldiers stand (orange rings, their collision radius), where their
## figures are drawn (blue diamonds), and the outline of the real army and of the drawn one. One
## MultiMesh for every mark and one mesh for the lines. The marks move every frame; the lines and
## the numbers, which need sorting, follow a few times a second.

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_army_stats.gd")
const SHADER := preload("res://prototypes/infantry/r5/shaders/r5_overlay.gdshader")
const CAPACITY := Army.CAPACITY * 2
const STRIDE := 16
const FIGURE_SIZE := 0.22
const LIFT := 0.03
const LINE_WIDTH := 0.05
const REAL_COLOR := Color(1.0, 0.45, 0.05)
const DRAWN_COLOR := Color(0.1, 0.85, 1.0)
const REFRESH_SECONDS := 0.2

## Metres between a real soldier and its figure: x the mean, y the largest.
var error := Vector2.ZERO

var _marks: MultiMesh
var _lines: ImmediateMesh
var _buffer := PackedFloat32Array()
var _radius: float = 0.2
var _since: float = REFRESH_SECONDS


## `radius` is a real soldier's collision radius.
func setup(radius: float) -> void:
	_radius = radius
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	_marks = MultiMesh.new()
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.use_custom_data = true
	_marks.instance_count = CAPACITY
	_marks.visible_instance_count = 0
	_marks.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.render_priority = 100
	var node := MultiMeshInstance3D.new()
	node.multimesh = _marks
	node.material_override = material
	_add(node)
	_lines = ImmediateMesh.new()
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.no_depth_test = true
	paint.render_priority = 99
	var outline := MeshInstance3D.new()
	outline.mesh = _lines
	outline.material_override = paint
	_add(outline)
	_buffer.resize(CAPACITY * STRIDE)


func draw(army: Army, delta: float) -> void:
	var frame := army.frame
	var n := army.real_count()
	for i in n:
		_put(i, frame.real_x[i], frame.real_z[i], _radius * 2.0, 0.0)
	for i in frame.figure_count:
		_put(n + i, frame.x[i], frame.z[i], FIGURE_SIZE, 1.0)
	_marks.buffer = _buffer
	_marks.visible_instance_count = n + frame.figure_count
	_since += delta
	if _since >= REFRESH_SECONDS:
		_since = 0.0
		error = Stats.position_error(army)
		_lines.clear_surfaces()
		_line(Stats.real_outline(army), REAL_COLOR)
		_line(Stats.drawn_outline(army), DRAWN_COLOR)


func mark_count() -> int:
	return _marks.visible_instance_count


func _put(i: int, x: float, z: float, size: float, kind: float) -> void:
	var o := i * STRIDE
	_buffer[o] = size
	_buffer[o + 3] = x
	_buffer[o + 5] = 1.0
	_buffer[o + 7] = LIFT
	_buffer[o + 10] = size
	_buffer[o + 11] = z
	_buffer[o + 12] = kind


## A closed polygon as a ribbon: a phone draws a plain line one hair thin.
func _line(points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3:
		return
	_lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_lines.surface_set_color(color)
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		var side := (b - a).normalized().orthogonal() * LINE_WIDTH * 0.5
		for corner: Vector2 in [a - side, a + side, b + side, a - side, b + side, b - side]:
			_lines.surface_add_vertex(Vector3(corner.x, LIFT, corner.y))
	_lines.surface_end()


func _add(node: GeometryInstance3D) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-20.0, -1.0, -20.0), Vector3(40.0, 3.0, 60.0))
	add_child(node)
