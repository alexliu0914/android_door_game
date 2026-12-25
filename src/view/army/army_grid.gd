class_name ArmyGrid
extends RefCounted
## Where the drawn army stands (P4-A6.1, ARCHITECTURE.md 6.1). Up to 300 soldiers fight, at most
## 150 figures are drawn (D34); the figures stand on the game's own round formation (Formation's
## hexagonal grid, nearest the centre first), spaced so that they cover the ground the real army
## covers. A grid point is called a "slot" and numbered in that order, so a smaller army is always
## the start of a larger one. Everything here is a pure function of head counts; one instance holds
## the grid's tables for the game's formation spacing.

const CAPACITY := SoldierStore.CAPACITY
## Up to this many soldiers everybody is drawn.
const FULL_COUNT := 30
## Figures for a full field, and the army size from which small squads are no longer spread out.
const DRAWN_AT_CAPACITY := 150
const SPREAD_ENDS_AT := 100
## How much further apart than the real ones a squad of up to FULL_COUNT is drawn.
const SMALL_SPREAD := 1.10
## Most real soldiers one figure stands for.
const MAX_LOAD := 3
## Distance between the rows of the grid, in spacings.
const ROW := 0.8660254037844386
## Middle of the real formation behind its front row, in spacings: SLOPE * sqrt(n) + BASE. The real
## value jumps a whole row when the foremost row empties; this straight line (at most half a
## spacing off from 20 to 300 soldiers) lets the drawn army glide instead.
const CENTRE_SLOPE := 0.5138
const CENTRE_BASE := -0.1190
## Grid cells either side of the centre in the slot lookup; 300 points reach 10.
const REACH := 16
const WIDTH := REACH * 2 + 1
const NEIGHBOURS := 6

## Metres between two real soldiers (battle.json formation_spacing).
var spacing: float
## Grid points in slot order for a spacing of 1: x to the right, y towards the rear.
var points := PackedVector2Array()
## The NEIGHBOURS slots next to every slot, -1 where the grid ends.
var near := PackedInt32Array()
## All slots front to back, left to right: the order in which the game fills its rows.
var front_order := PackedInt32Array()
var _cells := PackedInt32Array()
var _front := PackedFloat32Array()
var _rear := PackedFloat32Array()
var _half := PackedFloat32Array()


## The points are taken at the game's own spacing: which of two points as far out comes first
## depends on rounding, and the real soldiers must stand on the very same points.
func _init(formation_spacing: float) -> void:
	spacing = formation_spacing
	points = Formation.hex_points(spacing, CAPACITY)
	_cells.resize(WIDTH * WIDTH)
	_cells.fill(-1)
	var front := INF
	var rear := -INF
	var half := 0.0
	for slot in CAPACITY:
		var row := roundi(points[slot].y / spacing / ROW)
		var column := roundi(points[slot].x / spacing - 0.5 * posmod(row, 2))
		var at := Vector2(column + 0.5 * posmod(row, 2), row * ROW)
		points[slot] = at
		_cells[(row + REACH) * WIDTH + column + REACH] = slot
		front = minf(front, at.y)
		rear = maxf(rear, at.y)
		half = maxf(half, absf(at.x))
		_front.append(front)
		_rear.append(rear)
		_half.append(half)
	for slot in CAPACITY:
		for k in NEIGHBOURS:
			var turn := TAU * k / NEIGHBOURS
			near.append(slot_at(points[slot].x + cos(turn), points[slot].y + sin(turn)))
	var order := range(CAPACITY)
	order.sort_custom(
		func(a: int, b: int) -> bool:
			if points[a].y != points[b].y:
				return points[a].y < points[b].y
			return points[a].x < points[b].x
	)
	front_order = PackedInt32Array(order)


## Figures drawn for `real` soldiers.
static func drawn_count(real: int) -> int:
	var n := clampi(real, 0, CAPACITY)
	if n <= FULL_COUNT:
		return n
	var share := float(DRAWN_AT_CAPACITY - FULL_COUNT) / float(CAPACITY - FULL_COUNT)
	return roundi(FULL_COUNT + (n - FULL_COUNT) * share)


## Extra air for small squads: SMALL_SPREAD up to FULL_COUNT men, back to 1 at SPREAD_ENDS_AT.
static func spread(real: int) -> float:
	var t := float(SPREAD_ENDS_AT - real) / float(SPREAD_ENDS_AT - FULL_COUNT)
	return 1.0 + (SMALL_SPREAD - 1.0) * clampf(t, 0.0, 1.0)


## Metres between neighbouring figures.
func gap(real: int) -> float:
	var drawn := maxi(drawn_count(real), 1)
	return spacing * sqrt(float(maxi(real, 1)) / float(drawn)) * spread(real)


## Metres from the front line (z = 0) back to the grid's centre.
func shift(real: int) -> float:
	if drawn_count(real) >= real:
		return -front_z(real) * spacing * spread(real)
	return (CENTRE_SLOPE * sqrt(float(real)) + CENTRE_BASE) * spacing * spread(real)


## Metres from the front line to the rearmost figure.
func depth(real: int) -> float:
	if real <= 0:
		return 0.0
	return shift(real) + rear_z(drawn_count(real)) * gap(real)


## Foremost, rearmost and widest of the first n points, for a spacing of 1.
func front_z(n: int) -> float:
	return _front[clampi(n, 1, CAPACITY) - 1]


func rear_z(n: int) -> float:
	return _rear[clampi(n, 1, CAPACITY) - 1]


func half_width(n: int) -> float:
	return _half[clampi(n, 1, CAPACITY) - 1]


## The slot at a grid point (spacing 1), or -1 where the grid has none.
func slot_at(x: float, y: float) -> int:
	var row := roundi(y / ROW)
	var column := roundi(x - 0.5 * posmod(row, 2))
	if absi(row) > REACH or absi(column) > REACH:
		return -1
	return _cells[(row + REACH) * WIDTH + column + REACH]
