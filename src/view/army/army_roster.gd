class_name ArmyRoster
extends RefCounted
## The real soldiers as the drawn army needs them (P4-A6.1), read from SimWorld's read-only
## properties once a frame. The sim removes by swapping the last soldier into the gap, so an index
## means nothing from one frame to the next; sync() follows each soldier by its ident and says who
## left and who came. That comparison is the only source: events can be dropped when a buffer is
## full, the head count cannot.

const NOBODY := -1
## How near the wall a soldier counts as pressed against it, in metres.
const AT_WALL := 1e-3

var count: int = 0
var ident := PackedInt32Array()
var type := PackedInt32Array()
## Where each stands after the last step, in lane coordinates.
var x := PackedFloat32Array()
var z := PackedFloat32Array()
## Its place within the squad. The sim clamps soldiers to the wall; the place it walks to is kept
## here meanwhile, or the drawn army would lose its order whenever it is pressed against a wall.
var offset_x := PackedFloat32Array()
## The figure slot that stands for each soldier; NOBODY only while a change is worked out.
var link := PackedInt32Array()
## Whether the last step moved it within the squad.
var walks := PackedByteArray()

## What the last sync() found. Those who left: where they stood, their type and their slot.
var gone_x := PackedFloat32Array()
var gone_z := PackedFloat32Array()
var gone_type := PackedInt32Array()
var gone_slot := PackedInt32Array()
## The index of the newcomer that took the place of the one who left (CleanupSim's refill on the
## spot), or NOBODY.
var gone_heir := PackedInt32Array()
## Indices of the newcomers.
var came := PackedInt32Array()

var _rules: ArmyRules
var _step: int = -1
var _index := {}


func _init(rules: ArmyRules) -> void:
	_rules = rules


func clear() -> void:
	count = 0
	_step = -1
	for list: Variant in [ident, type, x, z, offset_x, link, walks]:
		list.clear()
	_forget_change()


## Reads the world. True when somebody left or came.
func sync(world: SimWorld) -> bool:
	_forget_change()
	var now := world.soldier_ident
	var changed := now != ident
	if changed:
		_follow(now, world.soldier_type)
	if changed or world.step_index != _step:
		_step = world.step_index
		_place(world)
	return changed


## Soldiers per unit type.
func per_type() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(_rules.types())
	for t in type:
		out[t] += 1
	return out


## The same without the newcomers of the last sync().
func survivors() -> PackedInt32Array:
	var out := per_type()
	for i in came:
		if link[i] == NOBODY:
			out[type[i]] -= 1
	return out


func _forget_change() -> void:
	gone_x.clear()
	gone_z.clear()
	gone_type.clear()
	gone_slot.clear()
	gone_heir.clear()
	came.clear()


## Moves every survivor's own values to its new index and lists the others.
func _follow(now: PackedInt32Array, types: PackedInt32Array) -> void:
	_index.clear()
	for i in count:
		_index[ident[i]] = i
	var n := now.size()
	var links := PackedInt32Array()
	var places := PackedFloat32Array()
	links.resize(n)
	places.resize(n)
	for i in n:
		var was: int = _index.get(now[i], NOBODY)
		if was == NOBODY:
			links[i] = NOBODY
			places[i] = INF
			came.append(i)
		else:
			links[i] = link[was]
			places[i] = offset_x[was]
			_index.erase(now[i])
	for id: int in _index:
		var i: int = _index[id]
		gone_x.append(x[i])
		gone_z.append(z[i])
		gone_type.append(type[i])
		gone_slot.append(link[i])
		var refilled := i < n and links[i] == NOBODY and types[i] == type[i]
		gone_heir.append(i if refilled else NOBODY)
	count = n
	ident = now
	type = types
	link = links
	offset_x = places


func _place(world: SimWorld) -> void:
	var squad_x := world.squad_x
	var edges := _rules.edge
	var before_z := z
	var same := before_z.size() == count and came.is_empty() and gone_x.is_empty()
	x = world.soldier_x
	z = world.soldier_z
	walks.resize(count)
	for i in count:
		var edge := edges[type[i]] - AT_WALL
		var at := x[i]
		var place := at - squad_x
		if at >= edge or at <= -edge:
			var known := offset_x[i]
			# Still pressed: it walks nowhere the wall lets us see.
			if known != INF and absf(squad_x + known) >= edge and known * at > 0.0:
				place = known
		walks[i] = int(
			not same or absf(place - offset_x[i]) > 1e-4 or absf(z[i] - before_z[i]) > 1e-4
		)
		offset_x[i] = place
