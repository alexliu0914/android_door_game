extends RefCounted
## Numbers and outlines for the debug overlay and the tests: how far what is seen is from what
## counts. Allocates; not for every frame of a measurement.

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const DIRECTIONS := 48


## Metres from each real soldier to its figure: x the mean, y the largest.
static func position_error(army: Army) -> Vector2:
	var n := army.real_count()
	if n == 0:
		return Vector2.ZERO
	var frame := army.frame
	var total := 0.0
	var most := 0.0
	for i in n:
		var k := army.figure_of(i)
		var dx := frame.x[k] - frame.real_x[i]
		var dz := frame.z[k] - frame.real_z[i]
		var distance := sqrt(dx * dx + dz * dz)
		total += distance
		most = maxf(most, distance)
	return Vector2(total / n, most)


## How many figures stand for 0, 1, 2 and 3 soldiers.
static func loads(army: Army) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(Army.Rules.MAX_LOAD + 1)
	for slot in army.figures.count:
		out[army.figures.load[slot]] += 1
	return out


## The line round the real soldiers and the one round the figures, as closed polygons on the lane.
static func real_outline(army: Army) -> PackedVector2Array:
	return Geometry2D.convex_hull(_points(army.frame.real_x, army.frame.real_z, army.real_count()))


static func drawn_outline(army: Army) -> PackedVector2Array:
	return Geometry2D.convex_hull(_points(army.frame.x, army.frame.z, army.frame.figure_count))


## How far the two reach apart, looking in 48 directions: x the mean, y the largest, in metres.
static func outline_error(army: Army) -> Vector2:
	var real := real_outline(army)
	var drawn := drawn_outline(army)
	var total := 0.0
	var most := 0.0
	for k in DIRECTIONS:
		var towards := Vector2.from_angle(TAU * k / DIRECTIONS)
		var gap := absf(_reach(real, towards) - _reach(drawn, towards))
		total += gap
		most = maxf(most, gap)
	return Vector2(total / DIRECTIONS, most)


static func _reach(points: PackedVector2Array, towards: Vector2) -> float:
	var out := -INF
	for point in points:
		out = maxf(out, point.dot(towards))
	return out


static func _points(x: PackedFloat32Array, z: PackedFloat32Array, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(n)
	for k in n:
		out[k] = Vector2(x[k], z[k])
	return out
