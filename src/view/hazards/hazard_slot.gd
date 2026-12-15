class_name HazardSlot
extends Node3D
## One pooled spike trap on screen (P3-16): a dark metal plate over the trap's width and depth,
## and a grid of spike cones in one MultiMesh. Raised spikes stand up with red tips; lowered ones
## are squashed flat into the plate. The grid is laid out only when the width changes, and raising
## or lowering only scales the spike node, so a scrolling trap costs a position write per frame.

const PLATE_HEIGHT := 0.06
const SPIKE_HEIGHT := 0.5
const SPIKE_RADIUS := 0.09
## Spike pitch in metres; a 9 m lane wide trap needs 30 columns.
const SPACING := 0.3
const MAX_COLS := 32
const MAX_ROWS := 4
## How tall a lowered spike is, as a share of a raised one: a stubble that hints at the danger.
const LOWERED := 0.12
const PLATE_IDLE := Color(0.2, 0.21, 0.24)
const PLATE_ARMED := Color(0.32, 0.12, 0.1)

var _plate: MeshInstance3D
var _plate_material: StandardMaterial3D
var _spikes: MultiMeshInstance3D
var _width: float = -1.0
var _depth: float = -1.0
var _raised: int = -1


func _init() -> void:
	_plate_material = StandardMaterial3D.new()
	_plate_material.albedo_color = PLATE_IDLE
	_plate_material.metallic = 0.5
	_plate_material.roughness = 0.6
	_plate = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_plate.mesh = box
	_plate.material_override = _plate_material
	_plate.position.y = PLATE_HEIGHT * 0.5
	add_child(_plate)
	_spikes = MultiMeshInstance3D.new()
	_spikes.multimesh = _make_spikes()
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/shaders/spike.gdshader")
	material.set_shader_parameter("height", SPIKE_HEIGHT)
	_spikes.material_override = material
	_spikes.position.y = PLATE_HEIGHT
	add_child(_spikes)
	visible = false


func show_hazard(x_min: float, x_max: float, z: float, depth: float, raised: bool) -> void:
	var width := maxf(x_max - x_min, 0.1)
	if width != _width or depth != _depth:
		_layout(width, depth)
	if int(raised) != _raised:
		_raised = int(raised)
		_spikes.scale = Vector3(1.0, 1.0 if raised else LOWERED, 1.0)
		_plate_material.albedo_color = PLATE_ARMED if raised else PLATE_IDLE
	position = Vector3((x_min + x_max) * 0.5, 0.0, z)
	visible = true


func is_raised() -> bool:
	return _raised == 1


## Spikes drawn now, for tests.
func spike_count() -> int:
	return _spikes.multimesh.visible_instance_count


## The plate's (width, depth) in metres, for tests.
func plate_size() -> Vector2:
	return Vector2(_plate.scale.x, _plate.scale.z)


func _layout(width: float, depth: float) -> void:
	_width = width
	_depth = depth
	_plate.scale = Vector3(width, PLATE_HEIGHT, depth)
	var cols := clampi(int(width / SPACING), 1, MAX_COLS)
	var rows := clampi(int(depth / SPACING), 1, MAX_ROWS)
	var mm := _spikes.multimesh
	for r in rows:
		for c in cols:
			# Odd rows shift half a pitch so the spikes read as a bed, not a fence.
			var shift := 0.5 * (r % 2) - 0.25
			var edge := width * 0.5 - SPIKE_RADIUS
			var x := clampf(((c + 0.5 + shift) / cols - 0.5) * width, -edge, edge)
			var zz := ((r + 0.5) / rows - 0.5) * depth
			var pos := Vector3(x, SPIKE_HEIGHT * 0.5, zz)
			mm.set_instance_transform(r * cols + c, Transform3D(Basis(), pos))
	mm.visible_instance_count = rows * cols


static func _make_spikes() -> MultiMesh:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = SPIKE_RADIUS
	cone.height = SPIKE_HEIGHT
	cone.radial_segments = 6
	cone.rings = 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = MAX_COLS * MAX_ROWS
	mm.visible_instance_count = 0
	mm.mesh = cone
	return mm
