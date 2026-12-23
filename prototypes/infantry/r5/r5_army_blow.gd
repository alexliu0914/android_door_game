extends RefCounted
## A boss's blow as it is seen: who goes down first, and where the bodies are thrown. Only the
## picture; who is lost was decided by the game's rule (r5_army_real.gd) before.
## The boss stands where his victims stood and the survivors close up over that place, so bodies
## left there would never be seen. They fly to either side of him instead, onto road where nobody
## stands: before the front line, and beside the army where the lane leaves room.

const Figures := preload("res://prototypes/infantry/r5/r5_army_figures.gd")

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
## army. A big loss needs more road.
const FAR_Z := -2.8
const FAR_Z_EACH := -0.03
## More road for each body beyond so many, or they would lie in two heaps.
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
## A landing hits all round its middle, a charge from the front row on.
var is_round: bool = false


func _init(middle: Vector2, lands: bool) -> void:
	at = middle
	is_round = lands


## How far into the army the blow reaches this place, in metres: those with the least fall first.
func depth_of(x: float, z: float) -> float:
	return Vector2(x, z).distance_to(at) if is_round else z


## Throws the last n fallen of `figures`. `edge`: the furthest a body may lie to either side.
func throw(
	figures: Figures, n: int, squad_x: float, edge: float, dice: RandomNumberGenerator
) -> void:
	var first := figures.fall_count - n
	var bodies: Array[int] = []
	for k in n:
		bodies.append(first + k)
	# From left to right, so nobody flies through another.
	bodies.sort_custom(func(a: int, b: int) -> bool: return figures.fall_x[a] < figures.fall_x[b])
	var left := maxf(at.x - CLEAR + edge, 0.0)
	var right := maxf(edge - at.x - CLEAR, 0.0)
	var to_left := roundi(n * left / (left + right))
	var far := FAR_Z + FAR_Z_EACH * n + FAR_Z_IN_CROWD * maxi(n - CROWD, 0)
	far = maxf(far, FURTHEST_Z)
	var beside := _half_width(figures, squad_x) + BESIDE_GAP
	for k in n:
		var goes_left := k < to_left
		var out := (
			(to_left - k - 0.5) / to_left if goes_left else (k - to_left + 0.5) / (n - to_left)
		)
		var x := at.x - CLEAR - out * left if goes_left else at.x + CLEAR + out * right
		var near := BESIDE_Z if absf(x - squad_x) > beside else FRONT_Z
		var along := fposmod(k * GOLDEN + dice.randf() * 0.15, 1.0)
		var z := lerpf(far, near, along)
		_send(figures, bodies[k], Vector2(x, z), dice)


func _send(figures: Figures, body: int, to: Vector2, dice: RandomNumberGenerator) -> void:
	var from := Vector2(figures.fall_x[body], figures.fall_z[body])
	var way := to - from
	var uneven := 1.0 + dice.randf_range(-UNEVEN, UNEVEN)
	figures.fall_way_x[body] = way.x
	figures.fall_way_z[body] = way.y
	figures.fall_high[body] = (HEIGHT + HEIGHT_EACH_METRE * way.length()) * uneven
	figures.fall_wait[body] = HIT_STOP + maxf(depth_of(from.x, from.y), 0.0) / WAVE_SPEED
	figures.fall_air[body] = FLIGHT_SECONDS + FLIGHT_SECONDS_EACH_METRE * way.length()
	# The clip falls backwards, so the back turns towards where the body flies.
	figures.fall_facing[body] = atan2(way.x, way.y) + dice.randf_range(-UNEVEN, UNEVEN)
	figures.fall_stay[body] = STAY_SECONDS


## How far the standing figures reach to either side of the squad's middle.
static func _half_width(figures: Figures, squad_x: float) -> float:
	var out := 0.0
	for slot in figures.count:
		out = maxf(out, absf(figures.last_x[figures.slot_figure[slot]] - squad_x))
	return out
