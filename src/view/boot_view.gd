class_name BootView
extends Node3D
## P0 boot scene: a block on a lane that follows relative drags. Proves input, camera and
## rendering on the phone before any gameplay exists.

@export var lane_width: float = 9.0

@onready var _camera: Camera3D = $Camera3D
@onready var _lane: MeshInstance3D = $Lane
@onready var _block: MeshInstance3D = $Block
@onready var _input: InputAdapter = $InputAdapter


static func clamp_to_lane(x: float, lane: float, body_width: float) -> float:
	var half_free := maxf(lane - body_width, 0.0) * 0.5
	return clampf(x, -half_free, half_free)


func _ready() -> void:
	(_lane.mesh as PlaneMesh).size.x = lane_width
	get_viewport().size_changed.connect(_update_drag_scale)
	_update_drag_scale()


func _process(delta: float) -> void:
	var x := _block.position.x + _input.consume_lateral_delta(delta)
	_block.position.x = clamp_to_lane(x, lane_width, _block_width())


func _block_width() -> float:
	return (_block.mesh as BoxMesh).size.x * _block.scale.x


# Maps one viewport pixel to world units at the block's depth, so a drag moves the block as far
# on screen as the finger moved.
func _update_drag_scale() -> void:
	var width := get_viewport().get_visible_rect().size.x
	if width <= 0.0:
		return
	var depth := -(_camera.global_transform.affine_inverse() * _block.global_position).z
	var screen_y := _camera.unproject_position(_block.global_position).y
	var left := _camera.project_position(Vector2(0.0, screen_y), depth)
	var right := _camera.project_position(Vector2(width, screen_y), depth)
	_input.drag_scale = (right.x - left.x) / width
