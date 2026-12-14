class_name InputAdapter
extends Node
## Turns touch drags, mouse drags and the A/D or arrow keys into one lateral displacement in
## world units. Drags are relative: the squad moves by how far the finger moved, not to where
## it is. P1 wraps consume_lateral_delta() into the SimInput fed to each sim step, so bots and
## replays can produce the same value without going through this node.

const NO_TOUCH := -1

## World units per viewport pixel of horizontal drag. The owner sets it from the camera so the
## body under the finger moves as far as the finger does.
@export var drag_scale: float = 0.01
## World units per second while a movement key is held.
@export var key_speed: float = 8.0

var _pending: float = 0.0
# Only the first finger steers; a second finger resting on the screen must not move the squad.
var _touch_index: int = NO_TOUCH


func _unhandled_input(event: InputEvent) -> void:
	handle_event(event)


func handle_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_handle_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _touch_index == NO_TOUCH:
			_touch_index = drag.index
		if drag.index == _touch_index:
			_pending += drag.relative.x * drag_scale
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_pending += motion.relative.x * drag_scale


## Returns the displacement accumulated since the last call and resets it. Held keys are read
## here, scaled by delta, so the result does not depend on node processing order.
func consume_lateral_delta(delta: float) -> float:
	var value := _pending + read_key_axis() * key_speed * delta
	_pending = 0.0
	return value


func read_key_axis() -> float:
	var axis := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		axis -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		axis += 1.0
	return axis


func _handle_touch(touch: InputEventScreenTouch) -> void:
	if touch.pressed and _touch_index == NO_TOUCH:
		_touch_index = touch.index
	elif not touch.pressed and touch.index == _touch_index:
		_touch_index = NO_TOUCH
