class_name CrateReadout
extends RefCounted
## Read-only view of the supply crates (SimWorld.crates). Getters only; arrays are copies.

var count: int:
	get:
		return _state.crates.count
var x: PackedFloat32Array:
	get:
		return _state.crates.x.slice(0, count)
var z: PackedFloat32Array:
	get:
		return _state.crates.z.slice(0, count)
var prev_z: PackedFloat32Array:
	get:
		return _state.crates.prev_z.slice(0, count)
var hp: PackedFloat32Array:
	get:
		return _state.crates.hp.slice(0, count)
var max_hp: PackedFloat32Array:
	get:
		return _state.crates.max_hp.slice(0, count)
## CrateReward.Kind of each crate.
var reward: PackedInt32Array:
	get:
		return _state.crates.reward.slice(0, count)
## Soldiers for COUNT, the bonus for SPD and ATK.
var amount: PackedFloat32Array:
	get:
		return _state.crates.amount.slice(0, count)
var width: float:
	get:
		return _state.registry.gates.crate_width
var depth: float:
	get:
		return _state.registry.gates.crate_depth

var _state: SimState


func _init(state: SimState) -> void:
	_state = state
