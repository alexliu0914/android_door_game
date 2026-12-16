class_name GateStore
extends RefCounted
## Gates in flight, structure of arrays (ARCHITECTURE.md 4.9). Every gate owns an arithmetic
## ladder of values: level k applies base + k x step. A plain gate has one level (levels = 1,
## step = 0); a growth gate has many, each one rounding unit of the effect apart (D20), so the
## store keeps three numbers per gate instead of one number per level.

const CAPACITY := 24

var count: int = 0
## Which gate row it belongs to; a row yields exactly one gate when passed.
var row := PackedInt32Array()
var effect := PackedInt32Array()
## Unit type a UNIT gate adds; -1 for every other gate.
var unit := PackedInt32Array()
var x_min := PackedFloat32Array()
var x_max := PackedFloat32Array()
var z := PackedFloat32Array()
var prev_z := PackedFloat32Array()
## The ladder: the value at level 0, the rise per level, and how many levels there are.
var base := PackedFloat32Array()
var step := PackedFloat32Array()
var levels := PackedInt32Array()
var level := PackedInt32Array()
## Bullet damage a growth gate needs for each level, fixed when the gate is made.
var level_hp := PackedFloat32Array()
## Bullet damage taken towards the next level (growth gates only).
var damage := PackedFloat32Array()
## A sealed gate's hit points left and at the start (P3-8); 0 for gates that were never sealed.
## While seal_hp > 0 the gate eats bullets and passing it gives nothing.
var seal_hp := PackedFloat32Array()
var seal_max := PackedFloat32Array()
## A risk gate's comparable safe gain: the soldiers the row's best plain gate gave when the row was
## made (P4-A1.5); NAN when nothing in the row compares, and for every other gate.
var compare_gain := PackedFloat32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


## Returns the new index, or -1 when the store is full. A plain gate is just its value.
func add(
	p_row: int,
	kind: int,
	x0: float,
	x1: float,
	gz: float,
	p_base: float,
	p_step: float = 0.0,
	p_levels: int = 1,
	p_level_hp: float = 0.0
) -> int:
	if count >= CAPACITY:
		return -1
	assert(p_levels >= 1 and (p_levels == 1 or p_step > 0.0), "a ladder rises strictly")
	var i := count
	row[i] = p_row
	effect[i] = kind
	unit[i] = -1
	x_min[i] = x0
	x_max[i] = x1
	z[i] = gz
	prev_z[i] = gz
	base[i] = p_base
	step[i] = p_step
	levels[i] = p_levels
	level[i] = 0
	level_hp[i] = p_level_hp
	damage[i] = 0.0
	seal_hp[i] = 0.0
	seal_max[i] = 0.0
	compare_gain[i] = NAN
	count += 1
	return i


func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		row[i] = row[last]
		effect[i] = effect[last]
		unit[i] = unit[last]
		x_min[i] = x_min[last]
		x_max[i] = x_max[last]
		z[i] = z[last]
		prev_z[i] = prev_z[last]
		base[i] = base[last]
		step[i] = step[last]
		levels[i] = levels[last]
		level[i] = level[last]
		level_hp[i] = level_hp[last]
		damage[i] = damage[last]
		seal_hp[i] = seal_hp[last]
		seal_max[i] = seal_max[last]
		compare_gain[i] = compare_gain[last]
	count = last


## The value the gate applies now.
func value(i: int) -> float:
	return base[i] + level[i] * step[i]


func is_growth(i: int) -> bool:
	return levels[i] > 1


## True while a growth gate can still rise, so it still eats bullets.
func can_grow(i: int) -> bool:
	return level[i] < levels[i] - 1


func arrays() -> Array:
	return [
		row,
		effect,
		unit,
		x_min,
		x_max,
		z,
		prev_z,
		base,
		step,
		levels,
		level,
		level_hp,
		damage,
		seal_hp,
		seal_max,
		compare_gain,
	]


func is_sealed(i: int) -> bool:
	return seal_hp[i] > 0.0
