class_name GateStore
extends RefCounted
## Gates in flight, structure of arrays (ARCHITECTURE.md 4.9). Every gate owns a value ladder in
## the flat `ladder` array: plain gates one value, growth gates several. Applying a gate always
## reads ladder[ladder_start + level].
##
## Ladder layout: slot i owns ladder[i * ladder_max, (i + 1) * ladder_max), so ladder_start is
## always i * ladder_max. remove() copies the last gate's segment into the freed slot, which
## keeps every live gate's ladder intact; the unused tail of a segment is always zero.

const CAPACITY := 12

var count: int = 0
## Which gate row it belongs to; a row yields exactly one gate when passed.
var row := PackedInt32Array()
var effect := PackedInt32Array()
var x_min := PackedFloat32Array()
var x_max := PackedFloat32Array()
var z := PackedFloat32Array()
var prev_z := PackedFloat32Array()
var ladder_start := PackedInt32Array()
var ladder_len := PackedInt32Array()
var level := PackedInt32Array()
## Bullet damage taken towards the next level (growth gates only).
var damage := PackedFloat32Array()
var ladder := PackedFloat32Array()
## Longest ladder a gate may have (growth.steps).
var ladder_max: int


func _init(p_ladder_max: int) -> void:
	ladder_max = maxi(p_ladder_max, 1)
	for array: Variant in arrays():
		array.resize(CAPACITY)
	ladder.resize(CAPACITY * ladder_max)


## Returns the new index, or -1 when the store is full. values is the whole ladder, lowest first.
func add(p_row: int, kind: int, x0: float, x1: float, gz: float, values: PackedFloat32Array) -> int:
	if count >= CAPACITY:
		return -1
	assert(values.size() >= 1 and values.size() <= ladder_max, "ladder does not fit its segment")
	var i := count
	row[i] = p_row
	effect[i] = kind
	x_min[i] = x0
	x_max[i] = x1
	z[i] = gz
	prev_z[i] = gz
	ladder_start[i] = i * ladder_max
	ladder_len[i] = values.size()
	level[i] = 0
	damage[i] = 0.0
	for k in ladder_max:
		ladder[i * ladder_max + k] = values[k] if k < values.size() else 0.0
	count += 1
	return i


func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		row[i] = row[last]
		effect[i] = effect[last]
		x_min[i] = x_min[last]
		x_max[i] = x_max[last]
		z[i] = z[last]
		prev_z[i] = prev_z[last]
		ladder_len[i] = ladder_len[last]
		level[i] = level[last]
		damage[i] = damage[last]
		for k in ladder_max:
			ladder[i * ladder_max + k] = ladder[last * ladder_max + k]
	count = last


## The value the gate applies now.
func value(i: int) -> float:
	return ladder[ladder_start[i] + level[i]]


func is_growth(i: int) -> bool:
	return ladder_len[i] > 1


## True while a growth gate can still rise, so it still eats bullets.
func can_grow(i: int) -> bool:
	return level[i] < ladder_len[i] - 1


func arrays() -> Array:
	return [row, effect, x_min, x_max, z, prev_z, ladder_start, ladder_len, level, damage]
