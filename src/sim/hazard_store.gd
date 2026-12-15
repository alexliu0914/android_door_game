class_name HazardStore
extends RefCounted
## Spike traps on the lane, structure of arrays (P3-16, D22, ARCHITECTURE.md 4.11).

const CAPACITY := 8

var count: int = 0
var x_min := PackedFloat32Array()
var x_max := PackedFloat32Array()
var z := PackedFloat32Array()
var prev_z := PackedFloat32Array()
## Seconds of one out-and-in cycle; 0 for spikes that are always out.
var period := PackedFloat32Array()
## Seconds into its cycle the trap was at step 0, so traps do not all move together.
var phase := PackedFloat32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


## Returns the new index, or -1 when the store is full.
func add(x0: float, x1: float, pz: float, p_period: float, p_phase: float) -> int:
	if count >= CAPACITY:
		return -1
	var i := count
	x_min[i] = x0
	x_max[i] = x1
	z[i] = pz
	prev_z[i] = pz
	period[i] = p_period
	phase[i] = p_phase
	count += 1
	return i


func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		for array: Variant in arrays():
			array[i] = array[last]
	count = last


func arrays() -> Array:
	return [x_min, x_max, z, prev_z, period, phase]
