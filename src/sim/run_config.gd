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

var _seed: int
var _mode: Mode
var _extra_soldiers: int


func _init(p_seed: int, p_mode: Mode = Mode.BATTLE, p_extra_soldiers: int = 0) -> void:
	_seed = p_seed
	_mode = p_mode
	_extra_soldiers = maxi(p_extra_soldiers, 0)
