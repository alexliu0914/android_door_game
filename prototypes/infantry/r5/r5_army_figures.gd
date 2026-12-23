extends RefCounted
## The drawn figures: who stands on which slot, where it is now, who has fallen. A figure has a
## fixed number here (its handle) for as long as it stands, and an id that is never used twice.
## Slots 0 .. count - 1 are always filled, nearest the centre first (r5_rules.gd). A fallen
## figure's place is closed by its neighbours each stepping one place in, in a line from the rim,
## so only a handful of figures move and nobody crosses the army.
## Real soldiers belong to a slot, not to the man on it: whoever steps into a place takes over the
## soldiers there, so the soldiers a figure stands for are always the ones round it.

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")

const CAPACITY := Rules.CAPACITY
const MAX_LOAD := Rules.MAX_LOAD
const NOBODY := -1
## Long ago, for "seconds since" values.
const NEVER := 1000.0
## The Defeat clip (24 frames at 30 FPS) and the moment the body needs to vanish after it.
const FALL_SECONDS := 0.8
const FALL_FADE_SECONDS := 0.3
const FALL_CAPACITY := 300
const FADE_SECONDS := 0.25
## form_up(): most rounds of changing places, and how far two ways must cross to count, in metres
## times spacings.
const UNTANGLE_TURNS := 20
const CROSSING := 1e-4

var count: int = 0
## By slot: who stands there, how many real soldiers belong to it, and which: MAX_LOAD entries for
## each slot, by store index, the first `load` of them in use.
var slot_figure := PackedInt32Array()
var load := PackedInt32Array()
var members := PackedInt32Array()
## By handle.
var ids := PackedInt32Array()
## BASELINE: 1 while it still walks to its soldier's own place after a change of mode.
var late := PackedByteArray()
## Where it was last drawn, in lane coordinates, and where it walks on from.
var last_x := PackedFloat32Array()
var last_z := PackedFloat32Array()
## Seconds since it appeared (below 0 while it waits its turn), was hit, and its recoil 0..1.
var age := PackedFloat32Array()
var hit := PackedFloat32Array()
var kick := PackedFloat32Array()
## Fallen bodies, oldest first: they belong to the ground, not to the squad.
var fall_count: int = 0
var fall_x := PackedFloat32Array()
var fall_z := PackedFloat32Array()
var fall_id := PackedInt32Array()
var fall_time := PackedFloat32Array()
## Height above the ground and turn about the upright axis while and after it was thrown.
var fall_y := PackedFloat32Array()
var fall_turn := PackedFloat32Array()
## Seconds until it shrinks away.
var fall_stay := PackedFloat32Array()
## A throw (r5_army_blow.gd): the whole way, its height, seconds before it and in the air (0 for
## one that drops where it stood), and the turn it ends with.
var fall_way_x := PackedFloat32Array()
var fall_way_z := PackedFloat32Array()
var fall_high := PackedFloat32Array()
var fall_wait := PackedFloat32Array()
var fall_air := PackedFloat32Array()
var fall_facing := PackedFloat32Array()
## Figures a change of mode no longer needs: they stand still in the squad and shrink away.
var fade_count: int = 0
var fade_x := PackedFloat32Array()
var fade_z := PackedFloat32Array()
var fade_id := PackedInt32Array()
var fade_time := PackedFloat32Array()

var _fall_lists: Array = []
var _free := PackedInt32Array()
var _next_id: int = 1


func _init() -> void:
	for array: Variant in [slot_figure, load, ids, late]:
		array.resize(CAPACITY)
	for array: Variant in [last_x, last_z, age, hit, kick]:
		array.resize(CAPACITY)
	members.resize(CAPACITY * MAX_LOAD)
	_fall_lists = [
		fall_x,
		fall_z,
		fall_id,
		fall_time,
		fall_y,
		fall_turn,
		fall_stay,
		fall_way_x,
		fall_way_z,
		fall_high,
		fall_wait,
		fall_air,
		fall_facing,
	]
	for array: Variant in _fall_lists:
		array.resize(FALL_CAPACITY)
	for array: Variant in [fade_x, fade_z, fade_id, fade_time]:
		array.resize(CAPACITY)
	clear()


func clear() -> void:
	count = 0
	fall_count = 0
	fade_count = 0
	slot_figure.fill(NOBODY)
	load.fill(0)
	_free.resize(CAPACITY)
	for k in CAPACITY:
		_free[k] = CAPACITY - 1 - k


## A new figure on the next free slot; `wait` seconds pass before it starts to grow in. The frame
## places it.
func appear(wait: float) -> void:
	var h := _free[_free.size() - 1]
	_free.resize(_free.size() - 1)
	slot_figure[count] = h
	load[count] = 0
	count += 1
	late[h] = 0
	kick[h] = 0.0
	renew(h, wait)


## Another man on the same place: a new id that grows in.
func renew(h: int, wait: float = 0.0) -> void:
	ids[h] = _next_id
	_next_id += 1
	age[h] = -wait
	hit[h] = NEVER


func member(slot: int, k: int) -> int:
	return members[slot * MAX_LOAD + k]


func attach(slot: int, soldier: int) -> void:
	members[slot * MAX_LOAD + load[slot]] = soldier
	load[slot] += 1


func detach(slot: int, soldier: int) -> void:
	var last := load[slot] - 1
	replace(slot, soldier, member(slot, last))
	load[slot] = last


## The slot gets `to` in place of `from`: another man, or the same one after the store moved him to
## another index.
func replace(slot: int, from: int, to: int) -> void:
	for k in load[slot]:
		if member(slot, k) == from:
			members[slot * MAX_LOAD + k] = to
			return


## The body of figure h goes down where it stands; the figure itself is untouched.
func drop_body(h: int) -> void:
	if fall_count == FALL_CAPACITY:
		_forget_fallen(1)
	fall_x[fall_count] = last_x[h]
	fall_z[fall_count] = last_z[h]
	fall_id[fall_count] = ids[h]
	fall_time[fall_count] = 0.0
	fall_y[fall_count] = 0.0
	fall_turn[fall_count] = 0.0
	fall_air[fall_count] = 0.0
	fall_stay[fall_count] = FALL_SECONDS
	fall_count += 1


## Figure h leaves the squad and shrinks away; squad_x turns its place into one within the squad.
func fade(h: int, squad_x: float) -> void:
	# Only several changes of mode within a quarter of a second fill the list.
	if fade_count < CAPACITY:
		fade_x[fade_count] = last_x[h] - squad_x
		fade_z[fade_count] = last_z[h]
		fade_id[fade_count] = ids[h]
		fade_time[fade_count] = 0.0
		fade_count += 1
	_free.append(h)


## The figure on this slot is gone; the hole waits for close_ranks() or pack().
func vacate(slot: int) -> void:
	_free.append(slot_figure[slot])
	slot_figure[slot] = NOBODY


## After `left` figures remain, fills every hole among the first `left` slots from the nearest
## figure standing outside them, along a line of neighbours. The soldiers of the slots given up
## are the caller's to place again.
func close_ranks(left: int) -> void:
	var extras := PackedInt32Array()
	for slot in range(left, count):
		if slot_figure[slot] != NOBODY:
			extras.append(slot)
	var points := Rules.points()
	for hole in left:
		if slot_figure[hole] != NOBODY:
			continue
		var best := 0
		for k in range(1, extras.size()):
			var d := points[extras[k]].distance_squared_to(points[hole])
			if d < points[extras[best]].distance_squared_to(points[hole]):
				best = k
		_pass_inwards(hole, extras[best])
		extras.remove_at(best)
	count = left


## After a blow that took whole rows, instead of close_ranks(): everybody forms up anew, each on
## the nearest place that keeps left men left and front men in front. Lines of neighbours, one for
## each of so many holes, would send people through each other.
func form_up(left: int) -> void:
	var standing := PackedInt32Array()
	for slot in count:
		if slot_figure[slot] != NOBODY:
			standing.append(slot_figure[slot])
	slot_figure.fill(NOBODY)
	for slot in left:
		slot_figure[slot] = standing[slot]
	count = left
	for turn in UNTANGLE_TURNS:
		if not _untangle():
			break


## Two figures whose ways would cross change places. Once there are none left, nobody comes nearer
## to another than 0.7 of their distance, as long as all set out and arrive together.
func _untangle() -> bool:
	var points := Rules.points()
	var changed := false
	for a in range(1, count):
		var h := slot_figure[a]
		var x := last_x[h]
		var z := last_z[h]
		var place := points[a]
		for b in a:
			var other := slot_figure[b]
			var to := points[b]
			var dx := x - last_x[other]
			var dz := z - last_z[other]
			if dx * (place.x - to.x) + dz * (place.y - to.y) < -CROSSING:
				slot_figure[b] = h
				h = other
				x = last_x[h]
				z = last_z[h]
				changed = true
		slot_figure[a] = h
	return changed


## Puts exactly these figures on the slots, in this order.
func arrange(handles: PackedInt32Array) -> void:
	count = handles.size()
	slot_figure.fill(NOBODY)
	for slot in count:
		slot_figure[slot] = handles[slot]
		load[slot] = 0


## Fills holes from the end without regard to place, each figure bringing its own soldier along.
func pack(left: int) -> void:
	var from := count - 1
	for hole in left:
		if slot_figure[hole] != NOBODY:
			continue
		while slot_figure[from] == NOBODY:
			from -= 1
		_move(from, hole)
		load[hole] = 0
		attach(hole, member(from, 0))
	count = left


## Ages the fallen and the fading and drops those that are done. The ground moves towards the
## camera at ground_speed.
func tick_leaving(delta: float, ground_speed: float) -> void:
	var gone_bodies := 0
	for k in fall_count:
		if fall_air[k] > 0.0:
			_fly(k, delta)
		fall_time[k] += delta
		fall_z[k] += ground_speed * delta
		if gone_bodies == k and fall_time[k] >= fall_stay[k] + FALL_FADE_SECONDS:
			gone_bodies += 1
	_forget_fallen(gone_bodies)
	for k in fade_count:
		fade_time[k] += delta
	var gone := _done(fade_time, fade_count, FADE_SECONDS)
	if gone > 0:
		for k in range(gone, fade_count):
			fade_x[k - gone] = fade_x[k]
			fade_z[k - gone] = fade_z[k]
			fade_id[k - gone] = fade_id[k]
			fade_time[k - gone] = fade_time[k]
		fade_count -= gone


## Size of fallen body k: whole while it goes down, then it shrinks away.
func fall_scale(k: int) -> float:
	return 1.0 - clampf((fall_time[k] - fall_stay[k]) / FALL_FADE_SECONDS, 0.0, 1.0)


## A thrown body goes on along its arc. By shares of the way, so it lands on the same place at
## every frame rate.
func _fly(k: int, delta: float) -> void:
	var before := clampf((fall_time[k] - fall_wait[k]) / fall_air[k], 0.0, 1.0)
	var now := clampf((fall_time[k] + delta - fall_wait[k]) / fall_air[k], 0.0, 1.0)
	fall_x[k] += fall_way_x[k] * (now - before)
	fall_z[k] += fall_way_z[k] * (now - before)
	fall_y[k] = 4.0 * fall_high[k] * now * (1.0 - now)
	fall_turn[k] = fall_facing[k] * minf(now * 2.0, 1.0)


## How many at the head of a list, oldest first, have lasted `seconds`.
static func _done(times: PackedFloat32Array, n: int, seconds: float) -> int:
	var gone := 0
	while gone < n and times[gone] >= seconds:
		gone += 1
	return gone


## Drops the first `gone` bodies.
func _forget_fallen(gone: int) -> void:
	if gone == 0:
		return
	for list: Variant in _fall_lists:
		for k in range(gone, fall_count):
			list[k - gone] = list[k]
	fall_count -= gone


## From `hole` towards slot `extra`: each figure on the way steps one place in. Places on the way
## that are holes themselves are stepped over; they get their own line.
func _pass_inwards(hole: int, extra: int) -> void:
	var points := Rules.points()
	var near := Rules.neighbours()
	var goal := points[extra]
	var open := hole
	var at := hole
	while at != extra:
		var next := extra
		var nearest := points[at].distance_squared_to(goal)
		for k in Rules.NEIGHBOURS:
			var slot := near[at * Rules.NEIGHBOURS + k]
			if slot >= 0 and points[slot].distance_squared_to(goal) < nearest - 1e-4:
				nearest = points[slot].distance_squared_to(goal)
				next = slot
		at = next
		if slot_figure[at] != NOBODY:
			_move(at, open)
			open = at


func _move(from: int, to: int) -> void:
	slot_figure[to] = slot_figure[from]
	slot_figure[from] = NOBODY
