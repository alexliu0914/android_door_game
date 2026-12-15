class_name ProjectileStore
extends RefCounted
## Projectiles in flight, structure of arrays (ARCHITECTURE.md 4.3). When full, WeaponSim merges
## a shot into a bullet of the same cell, or holds fire when there is none (4.9).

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
## Shots this bullet stands for: 1, or more after volley merging (damage is already summed).
var visual_count := PackedInt32Array()
## Sideways metres per metre flown along -z: tan of the pellet's angle in a fan, 0 when straight.
var drift := PackedFloat32Array()
## The weapon tier's look when it was fired (P3-14), for the view.
var look := PackedInt32Array()


func _init() -> void:
	for array: Variant in arrays():
		array.resize(CAPACITY)


func add(
	type: int,
	x: float,
	z: float,
	spd: float,
	rad: float,
	dmg: float,
	reach: float,
	p_drift: float = 0.0,
	p_look: int = 0
) -> int:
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
	visual_count[i] = 1
	drift[i] = p_drift
	look[i] = p_look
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
		visual_count[i] = visual_count[last]
		drift[i] = drift[last]
		look[i] = look[last]
	count = last


func arrays() -> Array:
	return [
		type_id,
		pos_x,
		pos_z,
		prev_x,
		prev_z,
		speed,
		radius,
		damage,
		travel_left,
		visual_count,
		drift,
		look,
	]
