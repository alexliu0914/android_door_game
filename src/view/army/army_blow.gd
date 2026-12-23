class_name ArmyBlow
extends RefCounted
## A boss's blow as it is seen (P4-A6.1): which figures go down first, and where the bodies are
## thrown. Only the picture; who is lost was decided by the sim (BossStrike) before.
## The boss stands where his victims stood and the survivors close up over that place, so bodies
## left there would never be seen. They fly to either side of him instead, onto road where nobody
## stands: before the front line, and beside the army where the lane leaves room.

## The survivors stay where they are for so long before they close ranks.
const HOLD_SECONDS := 0.4
## A thrown body lies until so long after the blow, then it shrinks away like the others.
const STAY_SECONDS := 1.8
## Everybody is still for a moment when the blow lands; then it runs through the rows.
const HIT_STOP := 0.045
const WAVE_SPEED := 24.0
## Metres from the boss's middle that he hides, arms included.
const CLEAR := 2.0
## Along the lane: the furthest up the road, and the nearest before the front line and beside the
## army. A big loss needs more road, a crowd more still, or they would lie in two heaps.
const FAR_Z := -2.8
const FAR_Z_EACH := -0.03
const CROWD := 20
const FAR_Z_IN_CROWD := -0.08
const FURTHEST_Z := -7.0
const FRONT_Z := -0.9
const BESIDE_Z := 1.6
## Air between a body and the army it lies beside.
const BESIDE_GAP := 0.55
const FLIGHT_SECONDS := 0.4
const FLIGHT_SECONDS_EACH_METRE := 0.04
const HEIGHT := 0.7
const HEIGHT_EACH_METRE := 0.12
## How much a body's height, place and turn may differ from the plan.
const UNEVEN := 0.35
const GOLDEN := 0.6180339887

## Middle of the blow in the lane.
var at := Vector2.ZERO
## A landing hits all round its middle, a charge or a smash from the front row on.
var is_round: bool = false


func _init(middle: Vector2, lands: bool) -> void:
	at = middle
	is_round = lands


## How far into the army the blow reaches this place, in metres: those with the least fall first.
func depth_of(x: float, z: float) -> float:
	return Vector2(x, z).distance_to(at) if is_round else z


## Throws the last n of `bodies`. `half` is how far the standing figures reach to either side of
## squad_x, `edge` the furthest a body may lie to either side.
func throw(bodies: ArmyBodies, n: int, squad_x: float, half: float, edge: float) -> void:
	var first := bodies.count - n
	var order: Array[int] = []
	for k in n:
		order.append(first + k)
	# From left to right, so nobody flies through another.
	order.sort_custom(func(a: int, b: int) -> bool: return bodies.x[a] < bodies.x[b])
	var left := maxf(at.x - CLEAR + edge, 0.0)
	var right := maxf(edge - at.x - CLEAR, 0.0)
	var to_left := roundi(n * left / maxf(left + right, 1e-3))
	var far := FAR_Z + FAR_Z_EACH * n + FAR_Z_IN_CROWD * maxi(n - CROWD, 0)
	far = maxf(far, FURTHEST_Z)
	for k in n:
		var goes_left := k < to_left
		var out := (
			(to_left - k - 0.5) / to_left if goes_left else (k - to_left + 0.5) / (n - to_left)
		)
		var x := at.x - CLEAR - out * left if goes_left else at.x + CLEAR + out * right
		x = clampf(x, -edge, edge)
		var near := BESIDE_Z if absf(x - squad_x) > half + BESIDE_GAP else FRONT_Z
		var z := lerpf(far, near, _dice(bodies.id[order[k]], 0))
		_send(bodies, order[k], Vector2(x, z))


func _send(bodies: ArmyBodies, k: int, to: Vector2) -> void:
	var from := Vector2(bodies.x[k], bodies.z[k])
	var way := to - from
	var id := bodies.id[k]
	bodies.way_x[k] = way.x
	bodies.way_z[k] = way.y
	bodies.high[k] = HEIGHT + HEIGHT_EACH_METRE * way.length()
	bodies.high[k] *= 1.0 + lerpf(-UNEVEN, UNEVEN, _dice(id, 1))
	bodies.wait[k] = HIT_STOP + maxf(depth_of(from.x, from.y), 0.0) / WAVE_SPEED
	bodies.air[k] = FLIGHT_SECONDS + FLIGHT_SECONDS_EACH_METRE * way.length()
	# The clip falls backwards, so the back turns towards where the body flies.
	bodies.facing[k] = atan2(way.x, way.y) + lerpf(-UNEVEN, UNEVEN, _dice(id, 2))
	bodies.stay[k] = STAY_SECONDS


## 0..1, spread evenly over consecutive ids: no random numbers, so a run looks the same twice.
static func _dice(id: int, k: int) -> float:
	return fposmod(id * GOLDEN + k * 0.37 + id * k * 0.21, 1.0)
