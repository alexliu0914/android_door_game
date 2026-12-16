class_name CrateStore
extends RefCounted
## Barrels on the lane, structure of arrays (P3-9, P3-13, ARCHITECTURE.md 4.11). A barrel whose
## hp reached 0 is broken: it stops eating bullets and hurting soldiers, and CrateSim removes it in
## the same step. Rows of up to 6 barrels, about 4 rows in sight at once.

const CAPACITY := 32

var count: int = 0
var x := PackedFloat32Array()
var half_width := PackedFloat32Array()
var z := PackedFloat32Array()
var prev_z := PackedFloat32Array()
var hp := PackedFloat32Array()
var max_hp := PackedFloat32Array()
## CrateReward.Kind.
var reward := PackedInt32Array()
## 1 for an explosive barrel (P3-17).
var explosive := PackedInt32Array()
## Soldiers for COUNT, the bonus (0.5 = +50%) for SPD and ATK, unused for WEAPON and NONE.
var amount := PackedFloat32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


## Returns the new index, or -1 when the store is full.
func add(
	px: float, p_half_width: float, pz: float, p_hp: float, p_reward: int, p_amount: float
) -> int:
	if count >= CAPACITY:
		return -1
	var i := count
	x[i] = px
	half_width[i] = p_half_width
	z[i] = pz
	prev_z[i] = pz
	hp[i] = p_hp
	max_hp[i] = p_hp
	reward[i] = p_reward
	amount[i] = p_amount
	explosive[i] = 0
	count += 1
	return i


func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		for array: Variant in arrays():
			array[i] = array[last]
	count = last


func arrays() -> Array:
	return [x, half_width, z, prev_z, hp, max_hp, reward, amount, explosive]
