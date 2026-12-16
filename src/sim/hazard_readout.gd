class_name HazardReadout
extends RefCounted
## Read-only view of the spike traps (SimWorld.hazards). Getters only; arrays are copies.

var count: int:
	get:
		return _state.hazards.count
var x_min: PackedFloat32Array:
	get:
		return _state.hazards.x_min.slice(0, count)
var x_max: PackedFloat32Array:
	get:
		return _state.hazards.x_max.slice(0, count)
var z: PackedFloat32Array:
	get:
		return _state.hazards.z.slice(0, count)
var prev_z: PackedFloat32Array:
	get:
		return _state.hazards.prev_z.slice(0, count)
## Whether each trap's spikes are out now.
var active: Array[bool]:
	get:
		var out: Array[bool] = []
		for i in count:
			out.append(HazardSim.is_out(_state, i))
		return out
var depth: float:
	get:
		return _state.registry.obstacles.spike_depth

var _state: SimState


func _init(state: SimState) -> void:
	_state = state
