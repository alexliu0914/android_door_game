class_name ArmyFigures
extends RefCounted
## The figures standing in the drawn army (P4-A6.1): who stands on which slot of the grid and what
## each is doing. A figure keeps one number here (its handle) as long as it stands, an id that is
## never used twice, and its unit type for life. Real soldiers belong to a slot, not to the figure
## on it: whoever steps into a place takes over the soldiers there, so the soldiers a figure stands
## for are always those round it.

const CAPACITY := ArmyGrid.CAPACITY
const MAX_LOAD := ArmyGrid.MAX_LOAD
const NOBODY := -1
## Long ago, for "seconds since" values.
const NEVER := 1000.0
## untangle(): most rounds of changing places, how many pairs of figures one call looks at, and how
## far two ways must cross to count, in metres times spacings.
const UNTANGLE_TURNS := 20
const PAIRS_PER_CALL := 1200
const CROSSING := 1e-4

## Slots 0 .. count - 1 are filled.
var count: int = 0
## By slot: who stands there, the unit type that belongs there, how many real soldiers belong to it
## and which: MAX_LOAD entries for each slot, by roster index, the first `load` of them in use.
var slot_figure := PackedInt32Array()
var slot_type := PackedInt32Array()
var load := PackedInt32Array()
var members := PackedInt32Array()
## By handle: id, unit type, and where it was last drawn, in lane coordinates.
var ids := PackedInt32Array()
var kind := PackedInt32Array()
var last_x := PackedFloat32Array()
var last_z := PackedFloat32Array()
## By handle: seconds since it appeared (below 0 while it waits its turn) and since it was hit, its
## recoil 0..1, and how far behind its place it comes in from.
var age := PackedFloat32Array()
var hit := PackedFloat32Array()
var kick := PackedFloat32Array()
var from_rear := PackedFloat32Array()

var _grid: ArmyGrid
var _free := PackedInt32Array()
var _next_id: int = 1
## untangle(): rounds left (0: nothing to do), the figure it goes on with, and whether this round
## changed anything.
var _rounds: int = 0
var _at: int = 1
var _changed: bool = false


func _init(grid: ArmyGrid) -> void:
	_grid = grid
	for array: Variant in [slot_figure, slot_type, load, ids, kind]:
		array.resize(CAPACITY)
	for array: Variant in [last_x, last_z, age, hit, kick, from_rear]:
		array.resize(CAPACITY)
	members.resize(CAPACITY * MAX_LOAD)
	clear()


## Ids start over too, so a new run looks the same as the first.
func clear() -> void:
	count = 0
	_rounds = 0
	_next_id = 1
	slot_figure.fill(NOBODY)
	load.fill(0)
	_free.resize(CAPACITY)
	for k in CAPACITY:
		_free[k] = CAPACITY - 1 - k


## Figures standing per unit type.
func per_type(types: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(types)
	for slot in count:
		if slot_figure[slot] != NOBODY:
			out[kind[slot_figure[slot]]] += 1
	return out


## Slots with somebody on them.
func standing() -> int:
	var n := 0
	for slot in count:
		n += int(slot_figure[slot] != NOBODY)
	return n


## A new figure of the slot's type on an empty slot; `wait` seconds pass before it starts to grow
## in, `rear` metres behind its place. The frame places it.
func appear(slot: int, wait: float, rear: float) -> void:
	var h := _free[_free.size() - 1]
	_free.resize(_free.size() - 1)
	slot_figure[slot] = h
	kind[h] = slot_type[slot]
	kick[h] = 0.0
	renew(h, wait, rear)


## Another man on the same place: a new id that grows in.
func renew(h: int, wait: float, rear: float) -> void:
	ids[h] = _next_id
	_next_id += 1
	age[h] = -wait
	hit[h] = NEVER
	from_rear[h] = rear


func member(slot: int, k: int) -> int:
	return members[slot * MAX_LOAD + k]


func attach(slot: int, soldier: int) -> void:
	members[slot * MAX_LOAD + load[slot]] = soldier
	load[slot] += 1


func detach(slot: int, soldier: int) -> void:
	var last := load[slot] - 1
	replace(slot, soldier, member(slot, last))
	load[slot] = last


func replace(slot: int, from: int, to: int) -> void:
	for k in load[slot]:
		if member(slot, k) == from:
			members[slot * MAX_LOAD + k] = to
			return


## The figure on this slot is gone; the hole waits for refit() or form_up().
func vacate(slot: int) -> void:
	_free.append(slot_figure[slot])
	slot_figure[slot] = NOBODY


## New slots for an army that changed: `types` gives the unit type of each. A figure whose slot
## still exists and still belongs to its type stays. The others move into the holes of their own
## type along a line of neighbours, each stepping one place on, so only a handful of figures move
## and nobody crosses the army. Slots nobody is left for stay empty: appear() fills them.
func refit(types: PackedInt32Array) -> void:
	_rounds = 0
	var strays := _lift_strays(types)
	for slot in types.size():
		slot_type[slot] = types[slot]
	count = types.size()
	for hole in count:
		if strays.is_empty():
			return
		if slot_figure[hole] == NOBODY:
			_fill(hole, strays)


## After a blow that took whole rows, instead of refit(): everybody forms up anew, front men in
## front, and untangle() then finds each the nearest place that keeps left men left. Lines of
## neighbours, one for each of so many holes, would send people through each other.
func form_up(types: PackedInt32Array) -> void:
	var standing := PackedInt32Array()
	for slot in _grid.front_order:
		if slot < count and slot_figure[slot] != NOBODY:
			standing.append(slot_figure[slot])
	slot_figure.fill(NOBODY)
	count = types.size()
	for slot in _grid.front_order:
		if slot >= count:
			continue
		slot_type[slot] = types[slot]
		for k in standing.size():
			if kind[standing[k]] == types[slot]:
				slot_figure[slot] = standing[k]
				standing.remove_at(k)
				break
	_rounds = UNTANGLE_TURNS
	_at = 1
	_changed = false


## Takes everybody off a slot that is no longer theirs. Pairs of (old slot, handle).
func _lift_strays(types: PackedInt32Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for slot in count:
		var h := slot_figure[slot]
		if h == NOBODY or (slot < types.size() and types[slot] == kind[h]):
			continue
		out.append(Vector2i(slot, h))
		slot_figure[slot] = NOBODY
	return out


## The nearest stray of the hole's type sets out for it.
func _fill(hole: int, strays: Array[Vector2i]) -> void:
	var points := _grid.points
	var best := NOBODY
	var nearest := INF
	for k in strays.size():
		if kind[strays[k].y] != slot_type[hole]:
			continue
		var d := points[strays[k].x].distance_squared_to(points[hole])
		if d < nearest:
			nearest = d
			best = k
	if best == NOBODY:
		return
	var open := _pass_on(hole, strays[best].x)
	slot_figure[open] = strays[best].y
	strays.remove_at(best)


## From `hole` towards `from`: each figure of the hole's type on the way steps one place on.
## Returns the place left for the one who comes from there.
func _pass_on(hole: int, from: int) -> int:
	var points := _grid.points
	var near := _grid.near
	var goal := points[from]
	var type := slot_type[hole]
	var open := hole
	var at := hole
	while true:
		var next := NOBODY
		var nearest := points[at].distance_squared_to(goal)
		for k in ArmyGrid.NEIGHBOURS:
			var slot := near[at * ArmyGrid.NEIGHBOURS + k]
			if slot < 0 or slot >= count or slot_type[slot] != type:
				continue
			if points[slot].distance_squared_to(goal) < nearest - 1e-4:
				nearest = points[slot].distance_squared_to(goal)
				next = slot
		if next == NOBODY:
			return open
		at = next
		# Holes on the way get their own line.
		if slot_figure[at] != NOBODY:
			slot_figure[open] = slot_figure[at]
			slot_figure[at] = NOBODY
			open = at
	return open


## Two figures of one type whose ways would cross change places. Once there are none left, nobody
## comes nearer to another than 0.7 of their distance, as long as all set out and arrive together.
## After form_up() everybody stands still for a moment (ArmyFrame.halt), so the work is spread over
## the frames of it: call this once in each.
func untangle() -> void:
	var pairs := 0
	while _rounds > 0 and pairs < PAIRS_PER_CALL:
		if _at >= count:
			_rounds = _rounds - 1 if _changed else 0
			_at = 1
			_changed = false
			continue
		_untangle_one(_at)
		pairs += _at
		_at += 1


func _untangle_one(a: int) -> void:
	var h := slot_figure[a]
	if h == NOBODY or age[h] <= 0.0:
		return
	var points := _grid.points
	var type := slot_type[a]
	var x := last_x[h]
	var z := last_z[h]
	var place := points[a]
	for b in a:
		var other := slot_figure[b]
		if other == NOBODY or slot_type[b] != type:
			continue
		var to := points[b]
		var dx := x - last_x[other]
		var dz := z - last_z[other]
		if dx * (place.x - to.x) + dz * (place.y - to.y) < -CROSSING and age[other] > 0.0:
			slot_figure[b] = h
			h = other
			x = last_x[h]
			z = last_z[h]
			_changed = true
	slot_figure[a] = h
