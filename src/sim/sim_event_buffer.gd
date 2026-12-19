class_name SimEventBuffer
extends RefCounted
## Events the sim reports to view/ (ARCHITECTURE.md 4.6). Fixed capacity; events beyond it are
## counted in dropped. Events only drive presentation, never gameplay.

enum Kind {
	ENEMY_HIT,
	ENEMY_KILLED,
	SOLDIER_KILLED,
	RUN_ENDED,
	SOLDIERS_ADDED,
	GATE_PASSED,
	GATE_GREW,
	SHOT_FIRED,
	SOLDIER_LANDED,
	OBJECT_HIT,
	SEAL_BROKEN,
	GATE_SEALED_PASSED,
	CRATE_BROKEN,
	BOSS_SPAWNED,
	BOSS_TELEGRAPH,
	BOSS_CHARGE_HIT,
	BOSS_PHASE_CHANGED,
	EXPLOSION,
	SPIKE_HIT,
	BOSS_JUMP_TELEGRAPH,
	BOSS_JUMP_LANDED,
	BOSS_ATTACK_CANCELLED,
	BOSS_SMASH_TELEGRAPH,
	BOSS_SMASH_LANDED,
	BOSS_DODGED,
	BOSS_ENRAGED,
	BOSS_RESCUE,
}

const CAPACITY := 4096

var count: int = 0
var dropped: int = 0
var kind := PackedInt32Array()
var x := PackedFloat32Array()
var z := PackedFloat32Array()
## ENEMY_HIT: damage dealt. SOLDIERS_ADDED: how many landed on the field (none
## to the reserve; no event when all went there). SOLDIER_LANDED (one per newcomer on the field,
## x and z where it stands): its SoldierStore.ident, for the view to follow it (P4-A5).
## GATE_PASSED: the applied value. GATE_GREW: the new value. SHOT_FIRED (one soldier's volley): the
## boss-fight aim as a drift, 0 when straight (BossAim, P4-A3).
## OBJECT_HIT (a bullet hit a seal, crate or the boss; x, z where): damage. SEAL_BROKEN: the gate's
## value. CRATE_BROKEN: the reward amount. BOSS_TELEGRAPH (x = where the charge will run): warning
## seconds. BOSS_CHARGE_HIT (x = the charge's line): soldiers knocked out. EXPLOSION: blast
## radius. SPIKE_HIT (x, z = the trap's centre): soldiers it felled this step.
## BOSS_JUMP_TELEGRAPH (x, z = where it will land): warning seconds. BOSS_JUMP_LANDED (x, z = where
## it landed): soldiers knocked out. BOSS_ATTACK_CANCELLED (x, z = the boss): 0.
## P4-A2: BOSS_SMASH_TELEGRAPH (x = the rectangle's centre, z = its near edge): warning seconds.
## BOSS_SMASH_LANDED (same place): soldiers knocked out. BOSS_DODGED (x = squad_x): the soldiers
## standing still would have cost. SOLDIER_KILLED: when the reserve refilled the place at once (the
## soldier is replaced where it stood), the newcomer's SoldierStore.ident (>= 1), else 0.
## BOSS_ENRAGED (x, z = the boss): 0. BOSS_RESCUE (x = squad_x; P4-A5): soldiers the emergency
## reinforcement sent to the field.
var value := PackedFloat32Array()
## ENEMY_KILLED, SOLDIER_KILLED, SOLDIERS_ADDED, SOLDIER_LANDED: type_id.
## RUN_ENDED: final SimWorld.Phase.
## GATE_PASSED, GATE_GREW, SEAL_BROKEN, GATE_SEALED_PASSED: GateEffect.Kind. SHOT_FIRED: the
## firing unit's type_id. CRATE_BROKEN: CrateReward.Kind. BOSS_TELEGRAPH, BOSS_PHASE_CHANGED,
## BOSS_CHARGE_HIT, BOSS_JUMP_TELEGRAPH, BOSS_JUMP_LANDED: the boss phase (0-based). OBJECT_HIT,
## BOSS_ATTACK_CANCELLED: -1. BOSS_SMASH_TELEGRAPH, BOSS_SMASH_LANDED: the boss phase.
## BOSS_DODGED: BossDodge.Result. BOSS_ENRAGED: BossSim.Alert (time pressure, then full enrage).
var ival := PackedInt32Array()


func _init() -> void:
	kind.resize(CAPACITY)
	x.resize(CAPACITY)
	z.resize(CAPACITY)
	value.resize(CAPACITY)
	ival.resize(CAPACITY)


func push(k: Kind, px: float, pz: float, v: float, iv: int) -> void:
	if count >= CAPACITY:
		dropped += 1
		return
	kind[count] = k
	x[count] = px
	z[count] = pz
	value[count] = v
	ival[count] = iv
	count += 1


func clear() -> void:
	count = 0
	dropped = 0


func count_of(k: Kind) -> int:
	var n := 0
	for i in count:
		if kind[i] == k:
			n += 1
	return n
