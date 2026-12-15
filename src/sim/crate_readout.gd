class_name CrateReadout
extends RefCounted
## Read-only view of the barrels (SimWorld.crates). Getters only; arrays are copies.

var count: int:
	get:
		return _state.crates.count
var x: PackedFloat32Array:
	get:
		return _state.crates.x.slice(0, count)
## Each barrel's half width (rows of fewer barrels have wider ones).
var half_width: PackedFloat32Array:
	get:
		return _state.crates.half_width.slice(0, count)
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
## 1 for each explosive barrel.
var explosive: PackedInt32Array:
	get:
		return _state.crates.explosive.slice(0, count)
var depth: float:
	get:
		return _state.registry.obstacles.depth

var _state: SimState


func _init(state: SimState) -> void:
	_state = state
