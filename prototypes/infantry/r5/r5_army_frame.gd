extends RefCounted
## What one frame draws, as packed arrays, and the walking that leads there. Positions 0 ..
## figure_count - 1 are the standing figures, the rest up to draw_count those shrinking away after
## a change of mode. The loops run for every figure in every frame: no allocations, no calls.

const Real := preload("res://prototypes/infantry/r5/r5_army_real.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Figures := preload("res://prototypes/infantry/r5/r5_army_figures.gd")

const CAPACITY := Figures.CAPACITY
## The most figures a frame can hold: a full field and as many shrinking away.
const DRAW_CAPACITY := CAPACITY * 2
const GROW_SECONDS := 0.25
const KICK_SECONDS := 0.08
## Where a growing army pressed against the wall pushes the squad's middle back in at once, the
## figures follow this much faster than the squad can slide, instead of jumping.
const CATCH_UP_SPEED := 4.0

var figure_count: int = 0
var draw_count: int = 0
var x := PackedFloat32Array()
var z := PackedFloat32Array()
var id := PackedInt32Array()
var scale := PackedFloat32Array()
## Seconds since it appeared, below 0 while it waits its turn.
var age := PackedFloat32Array()
## Recoil 1 .. 0 since the last shot of a soldier it stands for; one that stands for nobody at the
## moment copies another's. Bullets come from Army.real.shots alone.
var kick := PackedFloat32Array()
## Seconds since a soldier it stands for was hit; large if never.
var hit := PackedFloat32Array()
## The real soldiers, between the last two steps as the game draws them.
var real_x := PackedFloat32Array()
var real_z := PackedFloat32Array()
## Where the squad's middle is drawn.
var squad_x: float = 0.0
## Seconds the figures of C2 and C4 still hold their places (they slide with the squad).
var hold: float = 0.0
## Seconds until everybody is on his place, while they close up after a blow: all arrive together,
## so nobody runs into another. 0: each goes at walking speed.
var march: float = 0.0

## Metres the squad's middle may still go beyond its limited speed, because the thumb moved it.
var _free_way: float = 0.0
## How far the squad's middle slid this frame.
var _slide: float = 0.0
var _figures: Figures
var _real: Real


func _init(figures: Figures, real: Real) -> void:
	_figures = figures
	_real = real
	for array: Variant in [x, z, id, scale, age, kick, hit]:
		array.resize(DRAW_CAPACITY)
	real_x.resize(CAPACITY)
	real_z.resize(CAPACITY)


## Positions the real soldiers `alpha` of the way from the previous step to the current one. Until
## its first step a newcomer at the wall still has a place beyond it.
func place_real(alpha: float) -> void:
	var so := _real.soldiers
	var edge := _real.edge()
	var from_x := so.prev_x
	var from_z := so.prev_z
	var to_x := so.pos_x
	var to_z := so.pos_z
	for i in so.count:
		real_x[i] = clampf(from_x[i] + (to_x[i] - from_x[i]) * alpha, -edge, edge)
		real_z[i] = from_z[i] + (to_z[i] - from_z[i]) * alpha


## The thumb moved the squad by this much in the step just played.
func let_slide(pushed: float) -> void:
	_free_way += absf(pushed)


## The squad's middle. In BASELINE it is the game's; otherwise it goes at a limited speed where the
## game moves it at once without the thumb, and is exact as long as it only slides.
func follow_squad(alpha: float, delta: float, exact: bool) -> void:
	var s := _real.state
	var at := lerpf(s.prev_squad_x, s.squad_x, alpha)
	var before := squad_x
	if exact:
		squad_x = at
	else:
		squad_x = move_toward(squad_x, at, (_real.slide_speed + CATCH_UP_SPEED) * delta + _free_way)
	_slide = squad_x - before
	# What is left serves the rest of this step alone.
	_free_way = minf(_free_way, absf(s.squad_x - squad_x))


## The squad stands somewhere else from now on, without having slid there.
func put_squad(at: float) -> void:
	squad_x = at
	_slide = 0.0
	_free_way = 0.0


## BASELINE: every figure on its soldier's own point, once it has walked there after a change of
## mode.
func walk_to_soldiers(delta: float) -> void:
	var f := _figures
	var reach := _real.walk_speed() * delta
	for slot in f.count:
		var h := f.slot_figure[slot]
		var i := f.members[slot * Figures.MAX_LOAD]
		var to := Vector2(real_x[i], real_z[i])
		if f.late[h] == 1:
			var own := Vector2(f.last_x[h], f.last_z[h])
			own.x += clampf(to.x - own.x, minf(_slide, 0.0), maxf(_slide, 0.0))
			f.late[h] = int(own.distance_to(to) > reach)
			to = own.move_toward(to, reach)
		x[slot] = to.x
		z[slot] = to.y


## C2 and C4 (grid: the figures' spacing, and from the front line to the grid's centre): every
## figure is carried along by the squad's slide and walks towards its slot on the
## grid; one not visible yet waits right there. Near a wall, inwards: what would stand past it is
## spread evenly over a strip as wide as the overlap, twice as dense, so nobody stands inside
## another. Otherwise the figures are clamped to the wall as the real ones are.
func walk_to_slots(grid: Vector2, inwards: bool, delta: float) -> void:
	var f := _figures
	var points := Rules.points()
	var handles := f.slot_figure
	var last_x := f.last_x
	var last_z := f.last_z
	var ages := f.age
	var reach := _real.walk_speed() * delta
	var part := 1.0
	if hold > 0.0:
		hold -= delta
		reach = 0.0
	elif march > 0.0:
		part = minf(delta / march, 1.0)
		march -= delta
	var middle := squad_x
	var carried_left := minf(_slide, 0.0)
	var carried_right := maxf(_slide, 0.0)
	var edge := _real.edge()
	# From here on outwards the figures are pressed together; the edge itself if nobody is.
	var widest := grid.x * Rules.half_width(f.count)
	var from_right := minf(edge * 2.0 - middle - widest, edge)
	var from_left := maxf(-edge * 2.0 - middle + widest, -edge)
	for slot in f.count:
		var h := handles[slot]
		var at := points[slot]
		var to_x := middle + at.x * grid.x
		var to_z := at.y * grid.x + grid.y
		if to_x > from_right:
			to_x = from_right + (to_x - from_right) * 0.5 if inwards else minf(to_x, edge)
		elif to_x < from_left:
			to_x = from_left + (to_x - from_left) * 0.5 if inwards else maxf(to_x, -edge)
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
		x[slot] = to_x
		z[slot] = to_z


## After a blow: stand for `seconds`, then close up. `grid` as in walk_to_slots().
func halt(seconds: float, grid: Vector2) -> void:
	var f := _figures
	var points := Rules.points()
	var longest := 0.0
	for slot in f.count:
		var h := f.slot_figure[slot]
		var to := points[slot] * grid.x + Vector2(squad_x, grid.y)
		longest = maxf(longest, to.distance_to(Vector2(f.last_x[h], f.last_z[h])))
	hold = seconds
	march = longest / _real.walk_speed()


## Forget halt(): the places changed.
func go() -> void:
	hold = 0.0
	march = 0.0


## Everything but the places, and the figures shrinking away behind the standing ones.
func finish(delta: float) -> void:
	var f := _figures
	var decay := exp(-delta / KICK_SECONDS)
	for k in _real.shot_count:
		f.kick[f.slot_figure[_real.link[_real.shots[k]]]] = 1.0
	figure_count = f.count
	for slot in f.count:
		var h := f.slot_figure[slot]
		var old := f.age[h] + delta
		f.age[h] = old
		f.last_x[h] = x[slot]
		f.last_z[h] = z[slot]
		id[slot] = f.ids[h]
		age[slot] = old
		scale[slot] = clampf(old / GROW_SECONDS, 0.0, 1.0) if old < GROW_SECONDS else 1.0
		if f.load[slot] == 0 and slot > 0:
			# Nobody shoots from here for a moment (r5_army_links.gd), but a man who stands still in
			# a firing army would stand out: he recoils along with the one before him.
			f.kick[h] = kick[slot - 1]
		kick[slot] = f.kick[h]
		f.kick[h] *= decay
		hit[slot] = f.hit[h]
		f.hit[h] += delta
	draw_count = figure_count
	var edge := _real.edge()
	for k in f.fade_count:
		x[draw_count] = clampf(squad_x + f.fade_x[k], -edge, edge)
		z[draw_count] = f.fade_z[k]
		id[draw_count] = f.fade_id[k]
		scale[draw_count] = 1.0 - minf(f.fade_time[k] / Figures.FADE_SECONDS, 1.0)
		age[draw_count] = Figures.NEVER
		kick[draw_count] = 0.0
		hit[draw_count] = Figures.NEVER
		draw_count += 1
