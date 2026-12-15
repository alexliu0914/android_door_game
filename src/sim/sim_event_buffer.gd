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
}

const CAPACITY := 4096

var count: int = 0
var dropped: int = 0
var kind := PackedInt32Array()
var x := PackedFloat32Array()
var z := PackedFloat32Array()
## ENEMY_HIT: damage dealt. SOLDIERS_ADDED: how many landed on the field (none
## to the reserve; no event when all went there). SOLDIER_LANDED (one per newcomer on the field,
## x and z where it stands): unused.
## GATE_PASSED: the applied value. GATE_GREW: the new value. SHOT_FIRED: 1 (one soldier's volley).
var value := PackedFloat32Array()
## ENEMY_KILLED, SOLDIER_KILLED, SOLDIERS_ADDED, SOLDIER_LANDED: type_id.
## RUN_ENDED: final SimWorld.Phase.
## GATE_PASSED, GATE_GREW: GateEffect.Kind. SHOT_FIRED: the firing unit's type_id.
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
