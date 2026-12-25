class_name ArmyFrame
extends RefCounted
## Everything one frame of the drawn army shows, as packed arrays by instance (P4-A6.1), and the
## walking that leads there. 0 .. standing - 1 are the figures by slot, the rest up to count the
## bodies. SoldierRenderer copies it into its buffer. The loops run for every figure in every
## frame: no allocations, no calls.

const CAPACITY := ArmyGrid.DRAWN_AT_CAPACITY + ArmyBodies.CAPACITY
const GROW_SECONDS := 0.3
## A newcomer overshoots its full size by a little before it settles.
const OVERSHOOT := 1.7
const KICK_SECONDS := 0.08
## Metres per second the figures make up for a push the wall gave the squad (see lag).
const CATCH_UP_SPEED := 12.0

var standing: int = 0
var count: int = 0
var x := PackedFloat32Array()
var z := PackedFloat32Array()
var id := PackedInt32Array()
var kind := PackedInt32Array()
var size := PackedFloat32Array()
## Recoil 1 .. 0 since the last shot, and seconds since it was hit or, for a body, since it fell.
var kick := PackedFloat32Array()
var since := PackedFloat32Array()
## Height above the ground and turn about the upright axis: bodies thrown by a blow.
var y := PackedFloat32Array()
var turn := PackedFloat32Array()

## Where the squad's middle is drawn.
var squad_x: float = 0.0
## An army that grows while pressed against the wall is pushed back in at once by the sim, metres
## in one step. The figures walk that way instead: this is what is still to go. The thumb never
## adds to it, so steering has no delay.
var lag: float = 0.0
## Seconds the figures still hold their places (they slide with the squad).
var hold: float = 0.0
## Seconds until everybody is on his place while they close up after a blow: all arrive together,
## so nobody runs into another. 0: each goes at walking speed.
var march: float = 0.0
## Whether march is still to be worked out when hold ends (halt()).
var _marches: bool = false

var _figures: ArmyFigures
var _rules: ArmyRules
var _slide: float = 0.0


func _init(figures: ArmyFigures, rules: ArmyRules) -> void:
	_figures = figures
	_rules = rules
	for array: Variant in [x, z, id, kind, size, kick, since, y, turn]:
		array.resize(CAPACITY)


func clear() -> void:
	standing = 0
	count = 0
	put_squad(0.0)
	go()


## The squad stands here from now on, without having slid there.
func put_squad(at: float) -> void:
	squad_x = at
	lag = 0.0
	_slide = 0.0


## The squad's middle is at `at`; `pushed` metres of the way there since the last frame came from
## the wall and not from the player.
func slide_to(at: float, pushed: float, delta: float) -> void:
	lag = move_toward(lag - pushed, 0.0, CATCH_UP_SPEED * delta)
	var before := squad_x
	squad_x = at + lag
	_slide = squad_x - before


## Every figure is carried along by the squad's slide and walks towards its slot; one not visible
## yet waits right there. Near a wall, what would stand past it is spread evenly over a strip as
## wide as the overlap, twice as dense, so nobody stands inside another.
func walk(gap: float, shift: float, delta: float) -> void:
	var f := _figures
	var points := _rules.grid.points
	var handles := f.slot_figure
	var last_x := f.last_x
	var last_z := f.last_z
	var ages := f.age
	var reach := _rules.walk_speed * delta
	var part := 1.0
	if hold > 0.0:
		hold -= delta
		reach = 0.0
		if hold <= 0.0 and _marches:
			_plan_march(gap, shift)
	elif march > 0.0:
		part = minf(delta / march, 1.0)
		march -= delta
	var middle := squad_x
	var carried_left := minf(_slide, 0.0)
	var carried_right := maxf(_slide, 0.0)
	var wall := wall_strip(gap)
	for slot in f.count:
		var h := handles[slot]
		var at := points[slot]
		var to_x := middle + at.x * gap
		var to_z := at.y * gap + shift
		if to_x > wall.y:
			to_x = wall.y + (to_x - wall.y) * 0.5
		elif to_x < wall.x:
			to_x = wall.x + (to_x - wall.x) * 0.5
		if ages[h] > 0.0:
			var own_x := last_x[h]
			own_x += clampf(to_x - own_x, carried_left, carried_right)
			var dx := to_x - own_x
			var dz := to_z - last_z[h]
			var distance := (dx * dx + dz * dz) * part * part
			var share := part
			if distance > reach * reach:
				share *= reach / sqrt(distance)
			if share < 1.0:
				to_x = own_x + dx * share
				to_z = last_z[h] + dz * share
		last_x[h] = to_x
		last_z[h] = to_z


## Outside x .. y the figures are pressed together; the edges themselves if nobody is.
func wall_strip(gap: float) -> Vector2:
	var edge := _rules.edge[0]
	var widest := gap * _rules.grid.half_width(_figures.count)
	return Vector2(
		maxf(-edge * 2.0 - squad_x + widest, -edge), minf(edge * 2.0 - squad_x - widest, edge)
	)


## After a blow: stand for `seconds`, then close up, everybody arriving together.
func halt(seconds: float) -> void:
	hold = seconds
	march = 0.0
	_marches = true


## Forget halt(): the places changed.
func go() -> void:
	hold = 0.0
	march = 0.0
	_marches = false


## Long enough for the longest way at walking speed.
func _plan_march(gap: float, shift: float) -> void:
	_marches = false
	var f := _figures
	var points := _rules.grid.points
	var longest := 0.0
	for slot in f.count:
		var h := f.slot_figure[slot]
		var to := points[slot] * gap + Vector2(squad_x, shift)
		longest = maxf(longest, to.distance_to(Vector2(f.last_x[h], f.last_z[h])))
	march = longest / _rules.walk_speed


## Size of a figure so long after it appeared.
static func size_at(age: float) -> float:
	var left := 1.0 - clampf(age / GROW_SECONDS, 0.0, 1.0)
	return maxf(1.0 - left * left * ((OVERSHOOT + 1.0) * left - OVERSHOOT), 0.0)


## Share of the way in from the rear (ArmyFigures.from_rear) it still has to go.
static func way_left(age: float) -> float:
	var left := 1.0 - clampf(age / GROW_SECONDS, 0.0, 1.0)
	return left * left


## Everything but the places of the standing figures, then the bodies behind them.
func fill(bodies: ArmyBodies, delta: float) -> void:
	var f := _figures
	var decay := exp(-delta / KICK_SECONDS)
	standing = mini(f.count, ArmyGrid.DRAWN_AT_CAPACITY)
	for slot in standing:
		var h := f.slot_figure[slot]
		var old := f.age[h] + delta
		f.age[h] = old
		x[slot] = f.last_x[h]
		z[slot] = f.last_z[h]
		id[slot] = f.ids[h]
		kind[slot] = f.kind[h]
		size[slot] = 1.0
		y[slot] = 0.0
		if old < GROW_SECONDS:
			size[slot] = size_at(old)
			z[slot] += f.from_rear[h] * way_left(old)
		f.kick[h] *= decay
		kick[slot] = f.kick[h]
		f.hit[h] += delta
		since[slot] = f.hit[h]
	count = standing
	for k in mini(bodies.count, CAPACITY - standing):
		x[count] = bodies.x[k]
		z[count] = bodies.z[k]
		y[count] = bodies.y[k]
		turn[count] = bodies.turn[k]
		id[count] = bodies.id[k]
		kind[count] = bodies.kind[k]
		size[count] = bodies.size(k)
		kick[count] = 0.0
		since[count] = bodies.time[k] if bodies.fell(k) else ArmyFigures.NEVER
		count += 1
