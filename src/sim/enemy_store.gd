class_name EnemyStore
extends RefCounted
## Enemies, structure of arrays (ARCHITECTURE.md 4.3). add() refuses beyond CAPACITY;
## SpawnerSim keeps the refused spawns as pending and retries every step.

enum State { ADVANCING, MELEE }

const CAPACITY := 600
const NEVER_HIT := -1000000

var count: int = 0
var type_id := PackedInt32Array()
var pos_x := PackedFloat32Array()
var pos_z := PackedFloat32Array()
var prev_x := PackedFloat32Array()
var prev_z := PackedFloat32Array()
var hp := PackedFloat32Array()
var state := PackedInt32Array()
## Step index of the last hit, so view can flash it without an id per enemy.
var last_hit_step := PackedInt32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


## Returns the new index, or -1 when the store is full.
func add(type: int, x: float, z: float, health: float) -> int:
	if count >= CAPACITY:
		return -1
	var i := count
	type_id[i] = type
	pos_x[i] = x
	pos_z[i] = z
	prev_x[i] = x
	prev_z[i] = z
	hp[i] = health
	state[i] = State.ADVANCING
	last_hit_step[i] = NEVER_HIT
	count += 1
	return i


func remove(i: int) -> void:
	var last := count - 1
	if i != last:
		type_id[i] = type_id[last]
		pos_x[i] = pos_x[last]
		pos_z[i] = pos_z[last]
		prev_x[i] = prev_x[last]
		prev_z[i] = prev_z[last]
		hp[i] = hp[last]
		state[i] = state[last]
		last_hit_step[i] = last_hit_step[last]
	count = last


func arrays() -> Array:
	return [type_id, pos_x, pos_z, prev_x, prev_z, hp, state, last_hit_step]
