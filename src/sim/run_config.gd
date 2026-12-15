class_name RunConfig
extends RefCounted
## Everything that defines a run before its first step. Immutable: every field is get-only,
## so assigning to one is ignored.

enum Mode { BATTLE, STRESS }

var run_seed: int:
	get:
		return _seed
var mode: Mode:
	get:
		return _mode
## Soldiers added on top of battle.json's start_soldiers (permanent upgrades, P6).
var extra_soldiers: int:
	get:
		return _extra_soldiers

## Which level of levels.json to play (BATTLE mode); empty means the first.
var level_id: String:
	get:
		return _level_id

var _seed: int
var _mode: Mode
var _extra_soldiers: int
var _level_id: String


func _init(
	p_seed: int, p_mode: Mode = Mode.BATTLE, p_extra_soldiers: int = 0, p_level_id: String = ""
) -> void:
	_seed = p_seed
	_mode = p_mode
	_extra_soldiers = maxi(p_extra_soldiers, 0)
	_level_id = p_level_id
