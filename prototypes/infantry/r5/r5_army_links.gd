extends RefCounted
## Decides which figure stands for which real soldier: nobody for more than three, two rather
## than three, everybody for somebody once the army stands, and near. Soldiers change places all
## the time (the game shifts whole rows after a loss, and one at a row's end walks across the
## army), so links follow the places where both stand now: a soldier outside its figure's own
## ground moves to a nearer figure, or changes places with a soldier there, whenever that brings
## them closer together. Nothing of this is visible; it decides whose muzzle a shot leaves from
## and who falls.

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Figures := preload("res://prototypes/infantry/r5/r5_army_figures.gd")
const Real := preload("res://prototypes/infantry/r5/r5_army_real.gd")

const NOBODY := Figures.NOBODY
## Radius of a figure's own ground in figure spacings: the corners of its cell on the grid.
const OWN_GROUND := 0.58
## A change must shorten the summed squares of the distances by this many spacings squared, so
## links do not flip back and forth.
const LEAST_GAIN := 0.02
## From this many spacings away a walking soldier moves on even if its figure is left with nobody.
const FAR := 1.2
## What standing for a third soldier costs, in the same measure.
const CROWDING := 0.3
## One frame looks at every STRIDE-th soldier: at 60 FPS each has its turn ten times a second.
const STRIDE := 6
## Figures one frame checks for having nobody to stand for; 150 have their turn within 0.4 s.
const IDLE_LOOKS := 6
## Frames after a change until an idle figure may get its soldier from further than next door:
## before that the rows are still shifting and somebody will come by.
const QUIET_FRAMES := 60
## So many newcomers at once (a gate) are worth a look at the whole army there and then; fewer are
## left to follow().
const MANY := 12

var _figures: Figures
var _real: Real
var _points: PackedVector2Array
var _near: PackedInt32Array
## Metres between figures and from the front line to the grid's centre, as r5_rules.gd gives them.
var _spacing: float = 1.0
var _shift: float = 0.0
## Breadth-first search over the slots: queue, the slot each was reached from, and in which search.
var _queue := PackedInt32Array()
var _from := PackedInt32Array()
var _seen := PackedInt32Array()
var _search: int = 0
var _turn: int = 0
var _idle_turn: int = 0
var _quiet: int = 0


func _init(figures: Figures, real: Real) -> void:
	_figures = figures
	_real = real
	_points = Rules.points()
	_near = Rules.neighbours()
	for array: Variant in [_queue, _from, _seen]:
		array.resize(Rules.CAPACITY)


## Everybody's turn starts over, so a run repeats exactly.
func clear() -> void:
	_turn = 0
	_idle_turn = 0
	_quiet = 0


## Every figure of BASELINE stands for one soldier for good; newcomers pair up here.
func pair_up() -> void:
	var slot := 0
	for i in _real.soldiers.count:
		if _real.link[i] != NOBODY:
			continue
		while _figures.load[slot] > 0:
			slot += 1
		_join(i, slot)


## After the army changed: everybody without a figure gets one. In an army that grew the newcomers
## stand on their places already, so new figures get their soldiers at once; after losses the rows
## only start to shift, and follow() goes along.
func settle(spacing: float, shift: float, grown: bool) -> void:
	_spacing = spacing
	_shift = shift
	var placed := 0
	for i in _real.soldiers.count:
		if _real.link[i] == NOBODY:
			_place(i)
			placed += 1
	_quiet = 0
	if not grown:
		return
	if _figures.count == _real.soldiers.count:
		_link_same_points()
		return
	leave_nobody_idle()
	if placed >= MANY:
		_improve_from(0, 1)


func leave_nobody_idle() -> void:
	for slot in _figures.count:
		if _figures.load[slot] == 0:
			_pull_to(slot)


## Once a frame, for some of the soldiers and some of the figures in turn.
func follow() -> void:
	_quiet += 1
	if _quiet == QUIET_FRAMES and _figures.count == _real.soldiers.count:
		_link_same_points()
	_turn = (_turn + 1) % STRIDE
	_improve_from(_turn, STRIDE)
	for k in mini(IDLE_LOOKS, _figures.count):
		_idle_turn = (_idle_turn + 1) % _figures.count
		if _figures.load[_idle_turn] == 0 and (_quiet > QUIET_FRAMES or _helped(_idle_turn)):
			_pull_to(_idle_turn)


## Everybody is drawn and stands: soldier and figure share the same point of the grid.
func _link_same_points() -> void:
	var so := _real.soldiers
	var grid := _real.spacing()
	var front := Rules.front_z(so.count)
	for slot in _figures.count:
		_figures.load[slot] = 0
	for i in so.count:
		_join(i, Rules.slot_at(so.slot_x[i] / grid, so.slot_z[i] / grid + front))


func _improve_from(start: int, stride: int) -> void:
	var so := _real.soldiers
	var at_x := so.offset_x
	var at_z := so.offset_z
	var link := _real.link
	var load := _figures.load
	var ground := OWN_GROUND * OWN_GROUND * _spacing * _spacing
	for i in range(start, so.count, stride):
		var slot := link[i]
		var place := _points[slot]
		var dx := at_x[i] - place.x * _spacing
		var dz := at_z[i] - _shift - place.y * _spacing
		var distance := dx * dx + dz * dz
		if distance > ground or load[slot] == Figures.MAX_LOAD:
			_improve(i, slot, distance)


## Soldier i, `now` metres squared from its slot, looks at the slots round the place where it
## stands: one with room takes it over, otherwise two soldiers change places.
func _improve(i: int, own: int, now: float) -> void:
	var middle := _nearest_slot(i)
	var unit := _spacing * _spacing
	var far := FAR * FAR * unit
	var best := LEAST_GAIN * unit
	var taker := NOBODY
	var partner := NOBODY
	var relief := CROWDING * unit if _figures.load[own] == Figures.MAX_LOAD else 0.0
	for k in Rules.NEIGHBOURS + 1:
		var slot := middle if k == 0 else _near[middle * Rules.NEIGHBOURS + k - 1]
		if slot < 0 or slot >= _figures.count or slot == own:
			continue
		var gain := now - _distance_squared(i, slot)
		if gain + relief <= best:
			continue
		var held := _figures.load[slot]
		if _figures.load[own] > 1 and held < Figures.MAX_LOAD:
			var price := CROWDING * unit if held == Figures.MAX_LOAD - 1 else 0.0
			if gain + relief - price > best:
				best = gain + relief - price
				taker = slot
				partner = NOBODY
		for m in held:
			var other := _figures.member(slot, m)
			var theirs := _distance_squared(other, own)
			var swap := gain + _distance_squared(other, slot) - theirs
			# A long way must end here, not be handed to somebody else.
			if swap > best and theirs < far:
				best = swap
				taker = slot
				partner = other
	if taker == NOBODY:
		# On its way through the army it does not drag its figure's shots along: that one goes
		# without a soldier for a moment. Once everybody stands, every link is left as it is.
		if now > far and _is_walking(i):
			_figures.detach(own, i)
			_place(i)
	elif partner == NOBODY:
		_figures.detach(own, i)
		_join(i, taker)
	else:
		_figures.replace(own, i, partner)
		_figures.replace(taker, partner, i)
		_real.link[partner] = own
		_real.link[i] = taker


## Links soldier i to the slot nearest its place. If that one is full, it hands a soldier on to a
## neighbour, and so on along the shortest way to a slot with room.
func _place(i: int) -> void:
	var start := _nearest_slot(i)
	var at := _find(start, 0, Figures.MAX_LOAD - 1)
	while at != start:
		var giver := _from[at]
		_hand_over(giver, at)
		at = giver
	_join(i, start)


## Whether a neighbour stands for more than one.
func _helped(slot: int) -> bool:
	for k in Rules.NEIGHBOURS:
		var beside := _near[slot * Rules.NEIGHBOURS + k]
		if beside >= 0 and beside < _figures.count and _figures.load[beside] > 1:
			return true
	return false


## An idle figure gets a soldier the same way, from the nearest slot that has more than one.
func _pull_to(slot: int) -> void:
	var at := _find(slot, 2, Figures.MAX_LOAD)
	while at != slot:
		_hand_over(at, _from[at])
		at = _from[at]


## The slot fewest steps from `start` with `least` to `most` soldiers; _from then leads back to
## `start`.
func _find(start: int, least: int, most: int) -> int:
	_search += 1
	_seen[start] = _search
	_queue[0] = start
	var tail := 1
	var head := 0
	while head < tail:
		var at := _queue[head]
		head += 1
		var held := _figures.load[at]
		if held >= least and held <= most:
			return at
		for k in Rules.NEIGHBOURS:
			var slot := _near[at * Rules.NEIGHBOURS + k]
			if slot >= 0 and slot < _figures.count and _seen[slot] != _search:
				_seen[slot] = _search
				_from[slot] = at
				_queue[tail] = slot
				tail += 1
	push_error("no figure is free to stand for a soldier")
	return start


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


func _is_walking(i: int) -> bool:
	var so := _real.soldiers
	return so.offset_x[i] != so.slot_x[i] or so.offset_z[i] != so.slot_z[i]


func _join(i: int, slot: int) -> void:
	_figures.attach(slot, i)
	_real.link[i] = slot


## From where the soldier stands now to the slot's place on the grid. The figure itself may still
## be on its way there, a step or two off.
func _distance_squared(i: int, slot: int) -> float:
	var dx := _real.soldiers.offset_x[i] - _points[slot].x * _spacing
	var dz := _real.soldiers.offset_z[i] - _shift - _points[slot].y * _spacing
	return dx * dx + dz * dz


## The slot whose place on the grid soldier i is nearest to. The grid gives it at once; only at
## the rim, where that point may be empty, all are compared.
func _nearest_slot(i: int) -> int:
	var x := _real.soldiers.offset_x[i] / _spacing
	var z := (_real.soldiers.offset_z[i] - _shift) / _spacing
	var guess := Rules.slot_at(x, z)
	if guess >= 0 and guess < _figures.count:
		return guess
	var best := 0
	var nearest := INF
	for slot in _figures.count:
		var distance := _points[slot].distance_squared_to(Vector2(x, z))
		if distance < nearest:
			nearest = distance
			best = slot
	return best
