extends RefCounted
## Watches an r5_army.gd from frame to frame for everything a player would see as a jump, a
## flicker or a wrong count. Used by the r5 army and scenario tests.

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_army_stats.gd")
const WALK := 4.0
const SLACK := 0.002

## What went wrong, one line per kind and moment; empty means nothing did.
var problems := PackedStringArray()
var frames: int = 0
## Fastest any figure moved relative to the squad, in metres per second.
var top_speed: float = 0.0
var worst_error: float = 0.0
var mean_error: float = 0.0
var worst_outline: float = 0.0
## Most figures that stood for nobody at one moment.
var most_idle: int = 0
var falls: int = 0
var appeared: int = 0

var _before := {}
var _fallen := {}
var _squad: float = 0.0


func start(army: Army) -> void:
	_before = _seen(army)
	_fallen.clear()
	_squad = army.frame.squad_x


func check(army: Army, delta: float) -> void:
	frames += 1
	var now := _seen(army)
	_check_counts(army, now)
	_check_links(army)
	_check_moves(army, now, delta)
	var error := Stats.position_error(army)
	worst_error = maxf(worst_error, error.y)
	mean_error += (error.x - mean_error) / frames
	if army.real_count() > 0:
		worst_outline = maxf(worst_outline, Stats.outline_error(army).y)
	_before = now
	_squad = army.frame.squad_x


## id: Vector3(x, z, scale) of everything drawn standing or shrinking away.
func _seen(army: Army) -> Dictionary:
	var out := {}
	var frame := army.frame
	for k in frame.draw_count:
		out[frame.id[k]] = Vector3(frame.x[k], frame.z[k], frame.scale[k])
	return out


func _check_counts(army: Army, now: Dictionary) -> void:
	var due := Army.Rules.drawn_count(army.real_count(), army.mode())
	if army.frame.figure_count != due:
		_note("%d figures, %d due" % [army.frame.figure_count, due])
	if now.size() != army.frame.draw_count:
		_note("an id is drawn twice")
	for at: Vector3 in now.values():
		if not at.is_finite():
			_note("a place is not a number")
		if absf(at.x) > army.real.edge() + SLACK:
			_note("a figure stands in the wall")


func _check_links(army: Army) -> void:
	var total := 0
	most_idle = maxi(most_idle, Stats.loads(army)[0])
	for slot in army.figures.count:
		var load := army.figures.load[slot]
		total += load
		if load > Army.Rules.MAX_LOAD:
			_note("a figure stands for %d" % load)
		for k in load:
			if army.figure_of(army.figures.member(slot, k)) != slot:
				_note("a soldier and its figure disagree")
	if total != army.real_count():
		_note("%d soldiers are represented, %d exist" % [total, army.real_count()])


func _check_moves(army: Army, now: Dictionary, delta: float) -> void:
	var bodies := {}
	for k in army.figures.fall_count:
		bodies[army.figures.fall_id[k]] = Vector2(army.figures.fall_x[k], army.figures.fall_z[k])
	var squad := army.frame.squad_x - _squad
	for id: int in now:
		var at: Vector3 = now[id]
		if not _before.has(id):
			appeared += 1
			if at.z > delta / Army.Frame.GROW_SECONDS + SLACK:
				_note("figure %d popped up at scale %.2f" % [id, at.z])
			continue
		var was: Vector3 = _before[id]
		# Waiting for its turn to grow in, it is not to be seen yet.
		if was.z == 0.0:
			continue
		var dx := maxf(absf(at.x - was.x) - absf(squad), 0.0)
		var speed := Vector2(dx, at.y - was.y).length() / delta
		top_speed = maxf(top_speed, speed)
		if speed > WALK + 0.05:
			_note("figure %d went %.1f m/s" % [id, speed])
	for id: int in bodies:
		if _fallen.has(id):
			continue
		falls += 1
		if not _before.has(id):
			_note("body %d was never drawn standing" % id)
			continue
		var was: Vector3 = _before[id]
		if bodies[id].distance_to(Vector2(was.x, was.y)) > army.ground_speed * delta + SLACK:
			_note("body %d fell somewhere else" % id)
	for id: int in _before:
		if now.has(id) or bodies.has(id):
			continue
		if _before[id].z > delta / Army.Figures.FADE_SECONDS + SLACK:
			_note("figure %d vanished at scale %.2f" % [id, _before[id].z])
	_fallen = bodies


func _note(what: String) -> void:
	if problems.size() < 8:
		problems.append("frame %d: %s" % [frames, what])
