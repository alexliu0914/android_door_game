class_name LevelReadout
extends RefCounted
## Read-only view of the level's clock and power curve (SimWorld.level). Getters only.

var level_id: String:
	get:
		return _state.level.id
var level_name: String:
	get:
		return _state.level.display_name
## Seconds from the start to the boss.
var duration: float:
	get:
		return _state.level.duration
## Seconds of the level so far; stops when the boss arrives.
var time: float:
	get:
		return _state.level_time
## 0..1 towards the boss.
var progress: float:
	get:
		return _state.progress()
## Power a player who keeps up is expected to have now.
var expected_power: float:
	get:
		return _state.level.expected_power(_state.progress())
## Multiplier on enemy hit points and gate costs now.
var hp_scale: float:
	get:
		return _state.hp_scale()
var boss_started: bool:
	get:
		return _state.boss_started

var _state: SimState


func _init(state: SimState) -> void:
	_state = state
