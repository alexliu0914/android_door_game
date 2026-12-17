class_name SoldierStore
extends RefCounted
## Soldiers on the field, structure of arrays (ARCHITECTURE.md 4.3). add() refuses beyond
## CAPACITY; ArmyOps sends the overflow to the reserve.

const CAPACITY := 300
## trap_step of a place no obstacle has touched: before step 0 and not the step before it.
const NEVER := -2

var count: int = 0
var type_id := PackedInt32Array()
var pos_x := PackedFloat32Array()
var pos_z := PackedFloat32Array()
var prev_x := PackedFloat32Array()
var prev_z := PackedFloat32Array()
## Where the soldier stands now, relative to the squad centre. It walks towards the slot.
var offset_x := PackedFloat32Array()
var offset_z := PackedFloat32Array()
## The formation place Formation.relayout assigned, relative to the squad centre.
var slot_x := PackedFloat32Array()
var slot_z := PackedFloat32Array()
var hp := PackedFloat32Array()
## Seconds until the next shot; <= 0 means ready.
var fire_timer := PackedFloat32Array()
## The last step this place touched a barrel or spikes that fell soldiers (touch_trap).
var trap_step := PackedInt32Array()
## Who stands here (P4-A2): a number given to every soldier that enters the field, a refill
## included, that moves with it through swap-removes. Only the view reads it, to follow one
## soldier across steps (a refill growing back); no gameplay reads it, so it is not hashed.
var ident := PackedInt32Array()
var next_ident: int = 1


func _init() -> void:
	for array: Variant in [
		type_id,
		pos_x,
		pos_z,
		prev_x,
		prev_z,
		offset_x,
		offset_z,
		slot_x,
		slot_z,
		hp,
		fire_timer,
		trap_step,
		ident
	]:
		array.resize(CAPACITY)


## Returns the new index, or -1 when the store is full.
func add(type: int, x: float, z: float, off_x: float, off_z: float, health: float) -> int:
	if count >= CAPACITY:
		return -1
	var i := count
	type_id[i] = type
	pos_x[i] = x
	pos_z[i] = z
	prev_x[i] = x
	prev_z[i] = z
	offset_x[i] = off_x
	offset_z[i] = off_z
	slot_x[i] = off_x
	slot_z[i] = off_z
	hp[i] = health
	fire_timer[i] = 0.0
	trap_step[i] = NEVER
	renew(i)
	count += 1
	return i


## Soldier i is a new soldier (a refill taking the place): a new ident. Returns it.
func renew(i: int) -> int:
	ident[i] = next_ident
	next_ident += 1
	return ident[i]


## Swap-remove: the last soldier moves into slot i.
func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		type_id[i] = type_id[last]
		pos_x[i] = pos_x[last]
		pos_z[i] = pos_z[last]
		prev_x[i] = prev_x[last]
		prev_z[i] = prev_z[last]
		offset_x[i] = offset_x[last]
		offset_z[i] = offset_z[last]
		slot_x[i] = slot_x[last]
		slot_z[i] = slot_z[last]
		hp[i] = hp[last]
		fire_timer[i] = fire_timer[last]
		trap_step[i] = trap_step[last]
		ident[i] = ident[last]
	count = last


## Soldier i touches an obstacle that fells soldiers at `step`; true if it falls. A place loses one
## soldier per contact: CleanupSim refills it at once, and the newcomer, standing on the same
## barrel or spikes, must not fall too or one obstacle would drain the reserve through one place.
func touch_trap(i: int, step: int) -> bool:
	var first_touch := trap_step[i] < step - 1
	# Already dead of something else: the obstacle has taken nobody from this place yet.
	if first_touch and hp[i] <= 0.0:
		return false
	trap_step[i] = step
	return first_touch


func arrays() -> Array:
	return [
		type_id,
		pos_x,
		pos_z,
		prev_x,
		prev_z,
		offset_x,
		offset_z,
		slot_x,
		slot_z,
		hp,
		fire_timer,
		trap_step
	]
