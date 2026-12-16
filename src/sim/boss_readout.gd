class_name BossReadout
extends RefCounted
## Read-only view of the boss (SimWorld.boss). Getters only.

## On the field: from the boss fight's start until it dies.
var active: bool:
	get:
		return _state.boss_active
var hp: float:
	get:
		return _state.boss_hp
var max_hp: float:
	get:
		return _state.boss_max_hp
## 0-based; phase k + 1 starts below phase_thresholds[k] of max_hp.
var phase: int:
	get:
		return _state.boss_phase
var phase_count: int:
	get:
		return _def().phase_count()
## Fractions of max_hp where the phases change, for the health bar's marks.
var phase_thresholds: PackedFloat32Array:
	get:
		return _def().phase_thresholds.duplicate()
## BossSim.State.
var state: int:
	get:
		return _state.boss_state
var x: float:
	get:
		return _state.boss_x
var z: float:
	get:
		return _state.boss_z
var prev_x: float:
	get:
		return _state.boss_prev_x
var prev_z: float:
	get:
		return _state.boss_prev_z
var width: float:
	get:
		return _def().width
var depth: float:
	get:
		return _def().depth
## Where the warned charge will run, and the width of the strip the attack under way (or the
## next one, between attacks) covers.
var target_x: float:
	get:
		return _state.boss_target_x
var strip_width: float:
	get:
		var attacking := (
			_state.boss_state == BossSim.State.TELEGRAPH
			or _state.boss_state == BossSim.State.CHARGE
		)
		if attacking:
			return _state.boss_strip
		return _def().strip_width_at(_state.boss_phase, _state.boss_time)
## Warnings so far this fight (D24).
var attacks: int:
	get:
		return _state.boss_attacks
## Seconds of warning left while the state is TELEGRAPH.
var telegraph_left: float:
	get:
		return _state.boss_timer if _state.boss_state == BossSim.State.TELEGRAPH else 0.0
## Seconds since the boss appeared.
var fight_seconds: float:
	get:
		return _state.boss_time
## Whether the fight ran past its time limit and the boss speeds up (0..1 in enrage_level).
var enraged: bool:
	get:
		return _state.boss_active and _def().enrage_level(_state.boss_time) > 0.0
var enrage_level: float:
	get:
		return _def().enrage_level(_state.boss_time)
var display_name: String:
	get:
		return _def().display_name
var label: String:
	get:
		return _def().label

var _state: SimState


func _init(state: SimState) -> void:
	_state = state


func _def() -> BossDef:
	return _state.boss_def()
