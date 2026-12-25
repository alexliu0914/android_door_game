class_name ArmyLinks
extends RefCounted
## Decides which figure stands for which real soldier (P4-A6.1): one of its own type, nobody for
## more than three, everybody for somebody once the army stands, and near. Soldiers change places
## all the time (the game shifts whole rows after a loss), so links follow the places where both
## stand now: a soldier outside its figure's own ground moves to a nearer figure, or changes places
## with a soldier there, whenever that brings them closer together. Nothing of this is visible; it
## decides who falls and who is seen to be hit.

const NOBODY := ArmyFigures.NOBODY
const NEIGHBOURS := ArmyGrid.NEIGHBOURS
## Radius of a figure's own ground in figure spacings: the corners of its cell on the grid.
const OWN_GROUND := 0.58
## A change must shorten the summed squares of the distances by this many spacings squared, so
## links do not flip back and forth.
const LEAST_GAIN := 0.02
## From this many spacings away a walking soldier moves on even if its figure is left with nobody.
const FAR := 1.2
## What standing for a third soldier costs, in the same measure.
const CROWDING := 0.3
## Seconds in which every soldier and every figure has its turn, whatever the frame rate.
const TURN_SECONDS := 0.1
const IDLE_TURN_SECONDS := 0.4
## Seconds after a change until an idle figure may get its soldier from further than next door:
## before that the rows are still shifting and somebody will come by.
const QUIET_SECONDS := 1.0
## So many soldiers without a figure at once (a gate, a blow) are not placed one by one, each search
## going further than the last, but the whole army is dealt out anew.
const MANY := 12
## Soldiers per figure in the first round of that: the average of a full field.
const FAIR_LOAD := 2
## How far inside the outermost slots the rim is looked for, in spacings.
const RIM := 0.3

var _figures: ArmyFigures
var _roster: ArmyRoster
var _grid: ArmyGrid
## Metres between figures and from the front line to the grid's centre.
var _gap: float = 1.0
var _shift: float = 0.0
## Breadth-first search over the slots: queue, the slot each was reached from, and in which search.
var _queue := PackedInt32Array()
var _from := PackedInt32Array()
var _seen := PackedInt32Array()
var _search: int = 0
var _turn: float = 0.0
var _idle_turn: float = 0.0
var _quiet: float = 0.0
var _looked: int = 0


func _init(figures: ArmyFigures, roster: ArmyRoster, grid: ArmyGrid) -> void:
	_figures = figures
	_roster = roster
	_grid = grid
	for array: Variant in [_queue, _from, _seen]:
		array.resize(ArmyGrid.CAPACITY)


func clear() -> void:
	_turn = 0.0
	_idle_turn = 0.0
	_quiet = 0.0
	_looked = 0


## After the slots changed: rebuilds every slot's list from the links that still hold (the roster
## has new indices) and finds a figure for everybody else.
func settle(gap: float, shift: float) -> void:
	_gap = gap
	_shift = shift
	_quiet = 0.0
	var f := _figures
	var link := _roster.link
	var type := _roster.type
	f.load.fill(0)
	var lost := 0
	for i in _roster.count:
		var slot := link[i]
		if slot == NOBODY:
			lost += 1
			continue
		if slot >= f.count or f.slot_type[slot] != type[i] or f.load[slot] == ArmyFigures.MAX_LOAD:
			link[i] = NOBODY
			lost += 1
		else:
			f.attach(slot, i)
	if lost >= MANY:
		_deal_anew()
		return
	for i in _roster.count:
		if link[i] == NOBODY:
			_place(i)


## Everybody to the figure nearest to him, or a neighbour of it with room; follow() does the fine
## work in the next tenth of a second. After a blow the survivors still stand where the big army
## stood, but will close up to the front; they are dealt out as if they had, or all would crowd on
## the rear figures.
func _deal_anew() -> void:
	var f := _figures
	var link := _roster.link
	f.load.fill(0)
	var ahead := 0.0
	for z in _roster.z:
		ahead += z
	ahead = ahead / _roster.count - _shift
	for most: int in [FAIR_LOAD, ArmyFigures.MAX_LOAD]:
		for i in _roster.count:
			if most > FAIR_LOAD and link[i] != NOBODY:
				continue
			var slot := nearest(_roster.offset_x[i], _roster.z[i] - ahead, _roster.type[i])
			if f.load[slot] >= most:
				slot = _room_beside(slot, i, most)
			link[i] = slot
			if slot != NOBODY:
				f.attach(slot, i)
	for i in _roster.count:
		if link[i] == NOBODY:
			_place(i)
	_leave_nobody_idle()


## The neighbour of a full slot nearest to soldier i that stands for fewer than `most`, or NOBODY.
func _room_beside(slot: int, i: int, most: int) -> int:
	var type := _figures.slot_type[slot]
	var best := NOBODY
	var least := INF
	for k in NEIGHBOURS:
		var beside := _grid.near[slot * NEIGHBOURS + k]
		if not _is_open(beside, type) or _figures.load[beside] >= most:
			continue
		var distance := _distance_squared(i, beside)
		if distance < least:
			least = distance
			best = beside
	return best


## Once a frame, for some of the soldiers and some of the figures in turn.
func follow(delta: float) -> void:
	_quiet += delta
	var n := _roster.count
	var from := floori(_turn)
	_turn += n * delta / TURN_SECONDS
	var due := mini(floori(_turn) - from, n)
	if n == 0:
		return
	from %= n
	_improve_some(from, mini(from + due, n))
	_improve_some(0, from + due - n)
	_turn = fposmod(_turn, n)
	var slots := _figures.count
	_idle_turn += slots * delta / IDLE_TURN_SECONDS
	while _idle_turn >= 1.0:
		_idle_turn -= 1.0
		var slot := _next_slot(slots)
		if _figures.load[slot] == 0 and (_quiet > QUIET_SECONDS or _helped(slot)):
			_pull_to(slot)


func _next_slot(slots: int) -> int:
	_looked = (_looked + 1) % slots
	return _looked


func _leave_nobody_idle() -> void:
	for slot in _figures.count:
		if _figures.load[slot] == 0:
			_pull_to(slot)


func _improve_some(from: int, to: int) -> void:
	var at_x := _roster.offset_x
	var at_z := _roster.z
	var link := _roster.link
	var load := _figures.load
	var points := _grid.points
	var ground := OWN_GROUND * OWN_GROUND * _gap * _gap
	for i in range(from, to):
		var slot := link[i]
		var place := points[slot]
		var dx := at_x[i] - place.x * _gap
		var dz := at_z[i] - _shift - place.y * _gap
		var distance := dx * dx + dz * dz
		if distance > ground or load[slot] == ArmyFigures.MAX_LOAD:
			_improve(i, slot, distance)


## Soldier i, `now` metres squared from its slot, looks at the slots round the place where it
## stands: one with room takes it over, otherwise two soldiers change places.
func _improve(i: int, own: int, now: float) -> void:
	var middle := _nearest_slot(i)
	var type := _roster.type[i]
	var unit := _gap * _gap
	var best := LEAST_GAIN * unit
	var taker := NOBODY
	var partner := NOBODY
	var relief := CROWDING * unit if _figures.load[own] == ArmyFigures.MAX_LOAD else 0.0
	for k in NEIGHBOURS + 1:
		var slot := middle if k == 0 else _grid.near[middle * NEIGHBOURS + k - 1]
		if not _is_open(slot, type) or slot == own:
			continue
		var gain := now - _distance_squared(i, slot)
		if gain + relief <= best:
			continue
		var held := _figures.load[slot]
		if _figures.load[own] > 1 and held < ArmyFigures.MAX_LOAD:
			var price := CROWDING * unit if held == ArmyFigures.MAX_LOAD - 1 else 0.0
			if gain + relief - price > best:
				best = gain + relief - price
				taker = slot
				partner = NOBODY
		for m in held:
			var other := _figures.member(slot, m)
			var theirs := _distance_squared(other, own)
			var swap := gain + _distance_squared(other, slot) - theirs
			# A long way must end here, not be handed to somebody else.
			if swap > best and theirs < FAR * FAR * unit:
				best = swap
				taker = slot
				partner = other
	if taker != NOBODY:
		_change(i, own, taker, partner)
	elif now > FAR * FAR * unit and _roster.walks[i] == 1:
		# On its way through the army it does not drag its figure's part along: that one goes
		# without a soldier for a moment. Once everybody stands, every link is left as it is.
		_figures.detach(own, i)
		_place(i)


func _change(i: int, own: int, taker: int, partner: int) -> void:
	if partner == NOBODY:
		_figures.detach(own, i)
		_join(i, taker)
		return
	_figures.replace(own, i, partner)
	_figures.replace(taker, partner, i)
	_roster.link[partner] = own
	_roster.link[i] = taker


## Links soldier i to the slot nearest its place. If that one is full, it hands a soldier on to a
## neighbour, and so on along the shortest way to a slot with room.
func _place(i: int) -> void:
	var start := _nearest_slot(i)
	var at := _find(start, 0, ArmyFigures.MAX_LOAD - 1)
	while at != start:
		var giver := _from[at]
		_hand_over(giver, at)
		at = giver
	_join(i, start)


## Whether a neighbour stands for more than one.
func _helped(slot: int) -> bool:
	for k in NEIGHBOURS:
		var beside := _grid.near[slot * NEIGHBOURS + k]
		if _is_open(beside, _figures.slot_type[slot]) and _figures.load[beside] > 1:
			return true
	return false


## An idle figure gets a soldier the same way, from the nearest slot that has more than one.
func _pull_to(slot: int) -> void:
	var at := _find(slot, 2, ArmyFigures.MAX_LOAD)
	while at != slot:
		_hand_over(at, _from[at])
		at = _from[at]


## The slot of start's type fewest steps from `start` with `least` to `most` soldiers; _from then
## leads back to `start`. A band of one type may fall apart in two at a row's end: then the nearest
## such slot elsewhere deals with `start` directly.
func _find(start: int, least: int, most: int) -> int:
	_search += 1
	_seen[start] = _search
	_queue[0] = start
	var type := _figures.slot_type[start]
	var tail := 1
	var head := 0
	while head < tail:
		var at := _queue[head]
		head += 1
		if _figures.load[at] >= least and _figures.load[at] <= most:
			return at
		for k in NEIGHBOURS:
			var slot := _grid.near[at * NEIGHBOURS + k]
			if _is_open(slot, type) and _seen[slot] != _search:
				_seen[slot] = _search
				_from[slot] = at
				_queue[tail] = slot
				tail += 1
	var best := start
	var nearest := INF
	for slot in _figures.count:
		var held := _figures.load[slot]
		if _figures.slot_type[slot] != type or held < least or held > most:
			continue
		var d := _grid.points[slot].distance_squared_to(_grid.points[start])
		if d < nearest:
			nearest = d
			best = slot
	_from[best] = start
	return best


## The giver parts with the soldier for whom the change is best, or least bad.
func _hand_over(giver: int, taker: int) -> void:
	var chosen := NOBODY
	var best := -INF
	for k in _figures.load[giver]:
		var i := _figures.member(giver, k)
		var gain := _distance_squared(i, giver) - _distance_squared(i, taker)
		if gain > best:
			best = gain
			chosen = i
	_figures.detach(giver, chosen)
	_join(chosen, taker)


func _join(i: int, slot: int) -> void:
	_figures.attach(slot, i)
	_roster.link[i] = slot


func _is_open(slot: int, type: int) -> bool:
	return slot >= 0 and slot < _figures.count and _figures.slot_type[slot] == type


## From where the soldier stands now to the slot's place on the grid. The figure itself may still
## be on its way there, a step or two off.
func _distance_squared(i: int, slot: int) -> float:
	var place := _grid.points[slot]
	var dx := _roster.offset_x[i] - place.x * _gap
	var dz := _roster.z[i] - _shift - place.y * _gap
	return dx * dx + dz * dz


func _nearest_slot(i: int) -> int:
	return nearest(_roster.offset_x[i], _roster.z[i], _roster.type[i])


## The slot of a type nearest to a place within the squad. The grid gives it at once, for a place
## outside the army by way of its rim; where two types meet, all are compared. NOBODY when the type
## has no slot.
func nearest(at_x: float, at_z: float, type: int) -> int:
	var place := Vector2(at_x, at_z - _shift) / _gap
	var guess := _grid.slot_at(place.x, place.y)
	if _is_open(guess, type):
		return guess
	var rim := _grid.half_width(_figures.count) - RIM
	if place.length_squared() > rim * rim:
		var inside := place.normalized() * rim
		guess = _grid.slot_at(inside.x, inside.y)
		if _is_open(guess, type):
			return guess
	var best := NOBODY
	var least := INF
	var points := _grid.points
	var types := _figures.slot_type
	for slot in _figures.count:
		if types[slot] != type:
			continue
		var distance := points[slot].distance_squared_to(place)
		if distance < least:
			least = distance
			best = slot
	return best
