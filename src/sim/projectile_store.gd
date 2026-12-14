class_name ProjectileStore
extends RefCounted
## Projectiles in flight, structure of arrays (ARCHITECTURE.md 4.3). When full, WeaponSim holds
## fire instead of dropping shots (P1 stand-in for P2-6 volley merging).

const CAPACITY := 1500

var count: int = 0
## Unit type that fired it.
var type_id := PackedInt32Array()
var pos_x := PackedFloat32Array()
var pos_z := PackedFloat32Array()
var prev_x := PackedFloat32Array()
var prev_z := PackedFloat32Array()
var speed := PackedFloat32Array()
var radius := PackedFloat32Array()
var damage := PackedFloat32Array()
## Metres left before the projectile reaches the end of its range.
var travel_left := PackedFloat32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


func add(type: int, x: float, z: float, spd: float, rad: float, dmg: float, reach: float) -> int:
	if count >= CAPACITY:
		return -1
	var i := count
	type_id[i] = type
	pos_x[i] = x
	pos_z[i] = z
	prev_x[i] = x
	prev_z[i] = z
	speed[i] = spd
	radius[i] = rad
	damage[i] = dmg
	travel_left[i] = reach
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
		speed[i] = speed[last]
		radius[i] = radius[last]
		damage[i] = damage[last]
		travel_left[i] = travel_left[last]
	count = last


func arrays() -> Array:
	return [type_id, pos_x, pos_z, prev_x, prev_z, speed, radius, damage, travel_left]
