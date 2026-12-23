extends RefCounted
## Who is drawn, and where, for an army of n real soldiers (R5-3e). Pure functions, a port of
## tools/art/r5/army_math.py: the figures stand on the game's own round formation (Formation's
## hexagonal grid, nearest the centre first), so a smaller army is always the start of a larger
## one. Figures are numbered by that order, a "slot".
## BASELINE: every soldier on its own collision point. C2: everybody up to 30, then fewer (61 for
## 100, 150 for 300), small squads spread out. C4: C2's numbers with a tighter small squad.

enum Mode { BASELINE, C2, C4 }

const CAPACITY := SoldierStore.CAPACITY
## Up to this many soldiers everybody is drawn.
const FULL_COUNT := 30
## Figures for a full field, and the army size from which small squads are no longer spread.
const DRAWN_AT_CAPACITY := 150
const SPREAD_ENDS_AT := 100
const C2_SPREAD := 1.30
const C4_SPREAD := 1.10
const C4_SPREADS: Array[float] = [1.00, 1.10, 1.15]
## Most real soldiers one figure stands for. Two are the average of a full field; with a third
## allowed (a few figures need one) everybody finds a figure within its own ground.
const MAX_LOAD := 3
## Distance between the rows of the grid, in spacings.
const ROW := 0.8660254037844386
## Middle of the real formation behind its front row, in metres: CENTRE_SLOPE * sqrt(n) +
## CENTRE_BASE. The real value jumps a whole row when the foremost row empties; this straight line
## (20 to 300 soldiers, at most 0.20 m off) lets the drawn army glide instead.
const CENTRE_SLOPE := 0.2158
const CENTRE_BASE := -0.0500
## Grid cells either side of the centre in the slot lookup; 300 points reach 10.
const REACH := 16
const WIDTH := REACH * 2 + 1
const NEIGHBOURS := 6

static var _points := PackedVector2Array()
static var _cells := PackedInt32Array()
static var _near := PackedInt32Array()
static var _front := PackedFloat32Array()
static var _rear := PackedFloat32Array()
static var _half := PackedFloat32Array()


## Figures drawn for `real` soldiers.
static func drawn_count(real: int, mode: Mode) -> int:
	var n := clampi(real, 0, CAPACITY)
	if mode == Mode.BASELINE or n <= FULL_COUNT:
		return n
	var share := float(DRAWN_AT_CAPACITY - FULL_COUNT) / float(CAPACITY - FULL_COUNT)
	return roundi(FULL_COUNT + (n - FULL_COUNT) * share)


## Extra air for small squads: `at_full` times the spacing up to 30 men, back to 1 at 100.
static func small_spread(real: int, at_full: float) -> float:
	var t := float(SPREAD_ENDS_AT - real) / float(SPREAD_ENDS_AT - FULL_COUNT)
	return 1.0 + (at_full - 1.0) * clampf(t, 0.0, 1.0)


## Metres between neighbouring figures.
static func figure_spacing(real: int, drawn: int, spread: float, spacing: float) -> float:
	return spacing * sqrt(float(maxi(real, 1)) / float(maxi(drawn, 1))) * spread


## Metres from the front line (z = 0) back to the grid's centre.
static func figure_shift(real: int, drawn: int, spread: float, spacing: float) -> float:
	if drawn >= real:
		return -front_z(real) * spacing * spread
	return (CENTRE_SLOPE * sqrt(float(real)) + CENTRE_BASE) * spread


## Grid points in slot order for a spacing of 1, x to the right, y towards the rear.
static func points() -> PackedVector2Array:
	_build()
	return _points


## Foremost, rearmost and widest of the first n points, for a spacing of 1.
static func front_z(n: int) -> float:
	_build()
	return _front[clampi(n, 1, CAPACITY) - 1]


static func rear_z(n: int) -> float:
	_build()
	return _rear[clampi(n, 1, CAPACITY) - 1]


static func half_width(n: int) -> float:
	_build()
	return _half[clampi(n, 1, CAPACITY) - 1]


## The slot at a grid point (spacing 1), or -1 where the grid has none.
static func slot_at(x: float, y: float) -> int:
	_build()
	var row := roundi(y / ROW)
	var column := roundi(x - 0.5 * posmod(row, 2))
	if absi(row) > REACH or absi(column) > REACH:
		return -1
	return _cells[(row + REACH) * WIDTH + column + REACH]


## The six neighbours of every slot, six entries each, -1 where the grid ends.
static func neighbours() -> PackedInt32Array:
	_build()
	return _near


static func _build() -> void:
	if not _points.is_empty():
		return
	# Taken at the game's spacing: which of two points as far out comes first depends on rounding,
	# and the real soldiers must stand on the very same points.
	var spacing := DataRegistry.load_dir().battle.formation_spacing
	var made := Formation.hex_points(spacing, CAPACITY)
	_cells.resize(WIDTH * WIDTH)
	_cells.fill(-1)
	var front := INF
	var rear := -INF
	var half := 0.0
	for slot in CAPACITY:
		var row := roundi(made[slot].y / spacing / ROW)
		var column := roundi(made[slot].x / spacing - 0.5 * posmod(row, 2))
		var at := Vector2(column + 0.5 * posmod(row, 2), row * ROW)
		made[slot] = at
		_cells[(row + REACH) * WIDTH + column + REACH] = slot
		front = minf(front, at.y)
		rear = maxf(rear, at.y)
		half = maxf(half, absf(at.x))
		_front.append(front)
		_rear.append(rear)
		_half.append(half)
	_points = made
	for slot in CAPACITY:
		for k in NEIGHBOURS:
			var turn := TAU * k / NEIGHBOURS
			_near.append(slot_at(made[slot].x + cos(turn), made[slot].y + sin(turn)))
