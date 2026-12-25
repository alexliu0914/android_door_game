class_name ArmyBodies
extends RefCounted
## Figures that no longer stand in the drawn army (P4-A6.1): the fallen, who play the Defeat clip
## where they went down or are thrown by a boss's blow, lie for a moment and shrink away, and those
## a change of the figure count no longer needs, who just shrink. Pooled lists; the ground carries
## them along while the army runs.

const CAPACITY := 150
## The Defeat clip (24 frames at 30 FPS) and the moment the body needs to vanish after it.
const FALL_SECONDS := 0.8
const FALL_FADE_SECONDS := 0.3
const FADE_SECONDS := 0.25

var count: int = 0
var x := PackedFloat32Array()
var z := PackedFloat32Array()
var id := PackedInt32Array()
var kind := PackedInt32Array()
var time := PackedFloat32Array()
## Height above the ground and turn about the upright axis while and after it was thrown.
var y := PackedFloat32Array()
var turn := PackedFloat32Array()
## Seconds until it shrinks away; 0 for one that leaves without falling.
var stay := PackedFloat32Array()
## Size it had when it went down: a newcomer may not have grown to a whole man yet.
var whole := PackedFloat32Array()
## A throw (ArmyBlow): the whole way, its height, seconds before it and in the air (0 for one that
## drops where it stood), and the turn it ends with.
var way_x := PackedFloat32Array()
var way_z := PackedFloat32Array()
var high := PackedFloat32Array()
var wait := PackedFloat32Array()
var air := PackedFloat32Array()
var facing := PackedFloat32Array()

var _lists: Array = []


func _init() -> void:
	_lists = [x, z, id, kind, time, y, turn, stay, whole, way_x, way_z, high, wait, air, facing]
	for list: Variant in _lists:
		list.resize(CAPACITY)


func clear() -> void:
	count = 0


## Figure h goes down where it is drawn; `falls` false: it leaves and only shrinks away. Returns
## how many bodies that makes: none for a newcomer that nobody has seen yet.
func take(figures: ArmyFigures, h: int, falls: bool) -> int:
	var age := figures.age[h]
	if age <= 0.0:
		return 0
	if count == CAPACITY:
		_forget(1)
	x[count] = figures.last_x[h]
	z[count] = figures.last_z[h] + figures.from_rear[h] * ArmyFrame.way_left(age)
	whole[count] = ArmyFrame.size_at(age)
	id[count] = figures.ids[h]
	kind[count] = figures.kind[h]
	time[count] = 0.0
	y[count] = 0.0
	turn[count] = 0.0
	air[count] = 0.0
	stay[count] = FALL_SECONDS if falls else 0.0
	count += 1
	return 1


## Whether body k fell; the others stand while they shrink.
func fell(k: int) -> bool:
	return stay[k] > 0.0


## Size of body k: whole while it goes down, then it shrinks away.
func size(k: int) -> float:
	var over := time[k] - stay[k]
	var fade := FALL_FADE_SECONDS if fell(k) else FADE_SECONDS
	return whole[k] * (1.0 - clampf(over / fade, 0.0, 1.0))


## Ages everybody. The ground moves `ground` metres towards the camera.
func tick(delta: float, ground: float) -> void:
	var gone := 0
	for k in count:
		if air[k] > 0.0:
			_fly(k, delta)
		time[k] += delta
		z[k] += ground
		if gone == k and time[k] >= stay[k] + FALL_FADE_SECONDS:
			gone += 1
	_forget(gone)


## A thrown body goes on along its arc. By shares of the way, so it lands on the same place at
## every frame rate.
func _fly(k: int, delta: float) -> void:
	var before := clampf((time[k] - wait[k]) / air[k], 0.0, 1.0)
	var now := clampf((time[k] + delta - wait[k]) / air[k], 0.0, 1.0)
	x[k] += way_x[k] * (now - before)
	z[k] += way_z[k] * (now - before)
	y[k] = 4.0 * high[k] * now * (1.0 - now)
	turn[k] = facing[k] * minf(now * 2.0, 1.0)


## Drops the first `gone` bodies, the oldest.
func _forget(gone: int) -> void:
	if gone == 0:
		return
	for list: Variant in _lists:
		for k in range(gone, count):
			list[k - gone] = list[k]
	count -= gone
