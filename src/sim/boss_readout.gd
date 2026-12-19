class_name BossReadout
extends RefCounted
## Read-only view of the boss (SimWorld.boss). Getters only.

## P4-A5 (BossRefill, ARCHITECTURE.md 4.18). Seconds the reserve still waits after the last
## casualty, whether it is trickling in now, and how many soldiers a second that is.
var refill_wait_left: float:
	get:
		return _state.boss_refill_wait * SimState.DT
var refilling: bool:
	get:
		var s := _state
		var room := s.soldiers.count < SoldierStore.CAPACITY and s.soldiers.count > 0
		var open := s.boss_active and not s.boss_refill_stopped and s.boss_refill_wait == 0
		return open and room and ArmyOps.reserve_total(s) > 0
## D33: the ordinary refill ended for this fight (a fully enraged charge took someone).
var refill_stopped: bool:
	get:
		return _state.boss_refill_stopped
var refill_rate: float:
	get:
		return _state.battle.boss_refill_rate
## The fight's one emergency reinforcement: spent or not, how many it sent and the most it sends.
var rescue_used: bool:
	get:
		return _state.boss_rescue_used
var rescue_size: int:
	get:
		return _state.boss_rescue_size
var rescue_max: int:
	get:
		return _state.battle.boss_rescue_max
## The run was lost with soldiers still in the reserve: the field emptied after the reinforcement.
var front_wiped: bool:
	get:
		return _state.front_wiped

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
## Where the warned charge will run (or the jump land), and the width of the strip the charge under
## way (or the next one) covers.
var target_x: float:
	get:
		return _state.boss_target_x
var strip_width: float:
	get:
		if attacking and _state.boss_attack_kind == BossAttack.Kind.CHARGE:
			return _state.boss_strip
		return _def().strip_width_at(_state.boss_phase, _state.boss_time)
## P4-A (ARCHITECTURE.md 4.13). BossAttack.Kind of the attack under way, or the last; -1 before
## the first.
var attack_kind: int:
	get:
		return _state.boss_attack_kind
## From the warning's start to the end of the recovery.
var attacking: bool:
	get:
		var st := _state.boss_state
		return st != BossSim.State.ENTER and st != BossSim.State.REST
## BossMotion.Move.
var move_state: int:
	get:
		return _state.boss_move
## Where the warned jump lands (x is target_x); for a charge, the z it starts its run from.
var target_z: float:
	get:
		return _state.boss_target_z
## Radius of the warned circle of the jump under way, or of the phase's next jump; 0 if it has none.
var jump_radius: float:
	get:
		if attacking and _state.boss_attack_kind == BossAttack.Kind.JUMP:
			return _state.boss_strip
		var def := _def()
		return def.jump_radius[_state.boss_phase] if def.has_jump else 0.0
## Most of the field, as a share, the attack under way may take (locked with its warning).
var attack_hit_ratio: float:
	get:
		return _state.boss_hit_ratio
## Length of the current warning, for its countdown.
var telegraph_total: float:
	get:
		return _state.boss_warn_total
## 0..1 through the leap while the state is JUMP; 0 otherwise.
var jump_progress: float:
	get:
		if _state.boss_state != BossSim.State.JUMP:
			return 0.0
		return clampf(_state.boss_jump_t / _def().jump_airtime[_state.boss_attack_phase], 0.0, 1.0)
## Seconds the jump under way (or the phase's next one) flies: a player learns how long it takes.
var jump_airtime: float:
	get:
		var def := _def()
		if not def.has_jump:
			return 0.0
		var attacking_jump := attacking and _state.boss_attack_kind == BossAttack.Kind.JUMP
		return def.jump_airtime[_state.boss_attack_phase if attacking_jump else _state.boss_phase]
## Seconds left of the recovery while the state is RECOVER.
var recover_left: float:
	get:
		return _state.boss_timer if _state.boss_state == BossSim.State.RECOVER else 0.0
## Sideways speed (m/s) of the strafe.
var vx: float:
	get:
		return _state.boss_vx
## Distance the boss means to keep from the army's front between attacks.
var gap: float:
	get:
		return _state.boss_gap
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
## P4-A2 (ARCHITECTURE.md 4.15). Width and depth of the smash under way (or of the phase's next
## one); 0 for a boss without a smash. Its rectangle reaches from target_z to target_z + depth.
var smash_width: float:
	get:
		if attacking and _state.boss_attack_kind == BossAttack.Kind.SMASH:
			return _state.boss_strip
		var def := _def()
		return def.smash_width[_state.boss_phase] if def.has_smash else 0.0
var smash_depth: float:
	get:
		var def := _def()
		if not def.has_smash:
			return 0.0
		var smashing: bool = attacking and _state.boss_attack_kind == BossAttack.Kind.SMASH
		return def.smash_depth[_state.boss_attack_phase if smashing else _state.boss_phase]
## Soldiers the attack under way would take had the army stayed as it stood when warned.
var expected_loss: int:
	get:
		return _state.boss_expected_loss
## Whether the attack under way can be dodged at all (a lane-wide strip cannot).
var dodgeable: bool:
	get:
		return _state.boss_dodgeable
## Whether the smash could have come when the last attack was chosen.
var smash_ready: bool:
	get:
		return _state.boss_smash_ready
## Past the enrage ramp: only lane-wide charges from here on.
var fully_enraged: bool:
	get:
		return _state.boss_active and _def().fully_enraged(_state.boss_time)
## Fight seconds at which the time pressure starts, and at which the enrage is full.
var enrage_after: float:
	get:
		return _def().enrage_after
var enrage_full_at: float:
	get:
		return _def().enrage_after + _def().enrage_ramp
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
