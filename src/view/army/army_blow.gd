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

## A figure so far outside the warned area may still fall for a soldier inside it.
const MARGIN := 0.25

var _kind: BossAttack.Kind = BossAttack.Kind.CHARGE
## The warned area as the sim locked it (BossStrike): its middle across the lane, the landing point
## of a jump, half its width or its radius, and for a smash where it begins and ends.
var _at := Vector2.ZERO
var _reach: float = INF
var _near: float = -INF
var _far: float = INF


## The attack that has just landed; the readouts keep its area until the boss has recovered.
static func landed(boss: BossReadout) -> ArmyBlow:
	var out := ArmyBlow.new()
	out._kind = boss.attack_kind as BossAttack.Kind
	out._at = Vector2(boss.target_x, 0.0)
	match out._kind:
		BossAttack.Kind.JUMP:
			out._at.y = boss.target_z
			out._reach = boss.jump_radius
		BossAttack.Kind.SMASH:
			out._reach = boss.smash_width * 0.5
			out._near = boss.target_z
			out._far = boss.target_z + boss.smash_depth
		_:
			out._reach = boss.strip_width * 0.5
	return out


## Metres from this place to the warned area, 0 inside it.
func outside(x: float, z: float) -> float:
	if _kind == BossAttack.Kind.JUMP:
		return maxf(Vector2(x, z).distance_to(_at) - _reach, 0.0)
	var aside := maxf(absf(x - _at.x) - _reach, 0.0)
	return Vector2(aside, maxf(maxf(_near - z, z - _far), 0.0)).length()


func hits(x: float, z: float) -> bool:
	return outside(x, z) <= MARGIN


## In which order figures go down: those in the warned area first, from where the blow struck on;
## outside it only when too few stand inside, the nearest first.
func rank(x: float, z: float) -> float:
	var away := outside(x, z)
	return depth_of(x, z) if away <= MARGIN else 1000.0 * (1.0 + away)


## How far into the army the blow reaches this place, in metres: those with the least fall first.
func depth_of(x: float, z: float) -> float:
	return Vector2(x, z).distance_to(_at) if _kind == BossAttack.Kind.JUMP else z


## Throws n of `bodies` from `first` on. `half` is how far the standing figures reach to either
## side of squad_x, `edge` the furthest a body may lie to either side.
func throw(
	bodies: ArmyBodies, first: int, n: int, squad_x: float, half: float, edge: float
) -> void:
	var order: Array[int] = []
	for k in n:
		order.append(first + k)
	# From left to right, so nobody flies through another.
	order.sort_custom(func(a: int, b: int) -> bool: return bodies.x[a] < bodies.x[b])
	var left := maxf(_at.x - CLEAR + edge, 0.0)
	var right := maxf(edge - _at.x - CLEAR, 0.0)
	var to_left := roundi(n * left / maxf(left + right, 1e-3))
	var far := FAR_Z + FAR_Z_EACH * n + FAR_Z_IN_CROWD * maxi(n - CROWD, 0)
	far = maxf(far, FURTHEST_Z)
	for k in n:
		var goes_left := k < to_left
		var out := (
			(to_left - k - 0.5) / to_left if goes_left else (k - to_left + 0.5) / (n - to_left)
		)
		var x := _at.x - CLEAR - out * left if goes_left else _at.x + CLEAR + out * right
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
