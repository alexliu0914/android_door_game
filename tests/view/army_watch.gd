class_name ArmyWatch
extends RefCounted
## Watches the drawn army (ArmyMapper) from frame to frame against the world it shows, for
## everything a player would see as a jump, a flicker or a wrong count (P4-A6.1). Shared by the army
## tests and tools that measure how far figures stand from their soldiers.

const SLACK := 0.003
## Fastest a figure may move relative to the squad: walking, and the last bit of a push from the
## wall, which slides everybody alike.
const WALK := 4.0

## What went wrong, one line per kind and moment; empty means nothing did.
var problems := PackedStringArray()
var frames: int = 0
var top_speed: float = 0.0
var falls: int = 0
var appeared: int = 0
var hits: int = 0
## Metres between real soldiers and their figures: every frame's mean and largest, and all single
## distances in steps of a centimetre for percentiles.
var mean_error: float = 0.0
var worst_error: float = 0.0
var most_idle: int = 0
var histogram := PackedInt32Array()
## Longest time without a break that some soldier stood further than a metre from its figure.
var longest_far: float = 0.0

var _before := {}
## id: Vector3(x, z, size) as drawn in the last frame, newcomers on their way in included.
var _drawn := {}
var _kinds := {}
var _bodies := {}
var _squad: float = 0.0
var _far_since := {}
var _clock: float = 0.0


func _init() -> void:
	histogram.resize(600)


func start(army: ArmyMapper) -> void:
	_before = _seen(army)
	_drawn = _shown(army)
	_bodies.clear()
	_squad = army.frame.squad_x


## `ground`: metres the road moved this frame.
func check(army: ArmyMapper, world: SimWorld, delta: float, ground: float = 0.0) -> void:
	frames += 1
	_clock += delta
	var now := _seen(army)
	_check_counts(army, world, now)
	_check_links(army, world)
	_check_moves(army, now, delta, ground)
	_measure(army)
	_before = now
	_drawn = _shown(army)
	_squad = army.frame.squad_x


## The distance below which `share` of all single distances lie.
func percentile(share: float) -> float:
	var total := 0
	for n in histogram:
		total += n
	var seen := 0
	for k in histogram.size():
		seen += histogram[k]
		if seen >= total * share:
			return (k + 1) * 0.01
	return INF


## id: Vector3(x, z, size) of everybody standing, without the way newcomers come in.
func _seen(army: ArmyMapper) -> Dictionary:
	var out := {}
	var f := army.figures
	for slot in f.count:
		var h := f.slot_figure[slot]
		out[f.ids[h]] = Vector3(f.last_x[h], f.last_z[h], army.frame.size[slot])
	return out


static func _shown(army: ArmyMapper) -> Dictionary:
	var out := {}
	var f := army.frame
	for i in f.standing:
		out[f.id[i]] = Vector3(f.x[i], f.z[i], f.size[i])
	return out


func _check_counts(army: ArmyMapper, world: SimWorld, now: Dictionary) -> void:
	var n := world.soldier_count
	var due := ArmyGrid.drawn_count(n)
	if army.frame.standing != due or now.size() != due:
		_note("%d figures, %d due" % [army.frame.standing, due])
	var real := PackedInt32Array()
	real.resize(army.rules.types())
	for t in world.soldier_type:
		real[t] += 1
	var drawn := army.figures.per_type(army.rules.types())
	for t in real.size():
		if (real[t] > 0) != (drawn[t] > 0):
			_note("type %d: %d soldiers, %d figures" % [t, real[t], drawn[t]])
		if n > 0 and absf(drawn[t] - float(due) * real[t] / n) > 1.0 + 1e-4:
			_note("type %d has %d of %d figures for %d of %d" % [t, drawn[t], due, real[t], n])
	for id: int in now:
		var at: Vector3 = now[id]
		if not at.is_finite():
			_note("a place is not a number")
		if absf(at.x) > army.rules.edge[0] + SLACK:
			_note("a figure stands in the wall")


func _check_links(army: ArmyMapper, world: SimWorld) -> void:
	var f := army.figures
	var types := world.soldier_type
	var seen := 0
	var idle := 0
	for slot in f.count:
		var h := f.slot_figure[slot]
		if h == ArmyFigures.NOBODY:
			_note("slot %d is empty" % slot)
			return
		if _kinds.get(f.ids[h], f.kind[h]) != f.kind[h] or f.kind[h] != f.slot_type[slot]:
			_note("figure %d changed its type" % f.ids[h])
		_kinds[f.ids[h]] = f.kind[h]
		idle += int(f.load[slot] == 0)
		if f.load[slot] > ArmyGrid.MAX_LOAD:
			_note("a figure stands for %d" % f.load[slot])
		seen += f.load[slot]
		for k in f.load[slot]:
			var i := f.member(slot, k)
			if army.roster.link[i] != slot or types[i] != f.kind[h]:
				_note("soldier %d and its figure disagree" % i)
	most_idle = maxi(most_idle, idle)
	if seen != world.soldier_count:
		_note("%d soldiers are represented, %d exist" % [seen, world.soldier_count])


func _check_moves(army: ArmyMapper, now: Dictionary, delta: float, ground: float) -> void:
	var lying := {}
	for k in army.bodies.count:
		lying[army.bodies.id[k]] = Vector2(army.bodies.x[k], army.bodies.z[k])
		if not _bodies.has(army.bodies.id[k]) and army.bodies.fell(k):
			falls += 1
	var squad := absf(army.frame.squad_x - _squad)
	for slot in army.frame.standing:
		hits += int(army.frame.since[slot] <= delta * 1.01)
	for id: int in now:
		var at: Vector3 = now[id]
		if not _before.has(id):
			appeared += 1
			continue
		var was: Vector3 = _before[id]
		if was.z == 0.0 or delta <= 0.0:
			continue
		var dx := maxf(absf(at.x - was.x) - squad, 0.0)
		var speed := Vector2(dx, at.y - was.y).length() / delta
		top_speed = maxf(top_speed, speed)
		if speed > WALK + 0.05:
			_note(
				(
					"figure %d went %.1f m/s, size %.3f to %.3f, %s to %s, squad %.3f"
					% [id, speed, was.z, at.z, was, at, squad]
				)
			)
	for id: int in _before:
		if not now.has(id) and not lying.has(id) and (_drawn[id] as Vector3).z > 0.0:
			_note("figure %d vanished" % id)
	for k in army.bodies.count:
		var id := army.bodies.id[k]
		if _bodies.has(id) or not _drawn.has(id):
			continue
		var was: Vector3 = _drawn[id]
		if (lying[id] as Vector2).distance_to(Vector2(was.x, was.y)) > ground + squad + SLACK:
			_note("body %d fell somewhere else" % id)
		if absf(army.bodies.size(k) - was.z) > SLACK:
			_note("body %d changed its size from %.2f" % [id, was.z])
	_bodies = lying


func _measure(army: ArmyMapper) -> void:
	var all := army.errors()
	if all.is_empty():
		return
	var sum := 0.0
	var far := {}
	for i in all.size():
		var e := all[i]
		sum += e
		worst_error = maxf(worst_error, e)
		histogram[mini(floori(e * 100.0), histogram.size() - 1)] += 1
		if e > 1.0:
			var id := army.roster.ident[i]
			far[id] = _far_since.get(id, _clock)
			longest_far = maxf(longest_far, _clock - float(far[id]))
	_far_since = far
	mean_error += (sum / all.size() - mean_error) / frames


func _note(what: String) -> void:
	if problems.size() < 8:
		problems.append("frame %d: %s" % [frames, what])
