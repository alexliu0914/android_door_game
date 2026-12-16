class_name FillWatch
extends RefCounted
## How fast this bot's fire fills growth gates, from what a player sees: the progress bars
## (P4-A1.5). A gate being shot gets its own rate, measured over at least WINDOW seconds; a gate
## not yet shot is judged by the bot's experience, the average of the rates it saw before.

## Seconds between two readings of a bar.
const WINDOW := 0.5
## Progress per second assumed before any gate was watched: a bar filled in about 3 s.
const PRIOR := 0.3
## Weight of a new reading in the running average.
const LEARN := 0.2

## Running average of the fill rates seen so far.
var average: float = PRIOR
var _seen := {}
var _rate := {}


## Call once a step with the world as it stands.
func observe(world: SimWorld) -> void:
	var progress := world.gate_progress
	var levels := world.gate_levels
	var rows := world.gate_row
	var x0 := world.gate_x_min
	var now := world.step_index
	var alive := {}
	for i in rows.size():
		if levels[i] <= 1:
			continue
		var key := "%d:%.2f" % [rows[i], x0[i]]
		alive[key] = true
		if not _seen.has(key):
			_seen[key] = Vector2(now, progress[i])
			continue
		var last: Vector2 = _seen[key]
		var dt := (now - last.x) * SimWorld.DT
		if dt < WINDOW:
			continue
		var rate := (progress[i] - last.y) / dt
		_seen[key] = Vector2(now, progress[i])
		if rate > 0.0:
			_rate[key] = rate
			average = lerpf(average, rate, LEARN)
	for key: String in _seen.keys():
		if not alive.has(key):
			_seen.erase(key)
			_rate.erase(key)


## Expected progress per second on gate i while the squad aims at it.
func rate_of(world: SimWorld, i: int) -> float:
	var key := "%d:%.2f" % [world.gate_row[i], world.gate_x_min[i]]
	return float(_rate.get(key, average))
