extends RefCounted
## The army of the R5 prototype: real soldiers (r5_army_real.gd, the game's own rules) and the
## figures drawn for them (r5_army_figures.gd, r5_rules.gd). No nodes and no engine randomness, so
## a run with the same seed, calls and frame times repeats exactly.
##
## Call the changes (add, or real.pick_... and bury), then advance(delta) once a frame, then draw
## frame.draw_count figures. All places are lane coordinates in metres; the army runs towards -z.
## A soldier's shots (real.shots, 0 .. real.shot_count - 1, by soldier) leave from the muzzle of
## figure_of(soldier); hits and losses stay the real soldier's.
##
## Movement, relative to the squad: a figure never goes faster than the game's soldiers walk
## (battle.json squad.formation_move_speed, 4 m/s). On top of that the whole army slides with the
## squad. A new figure grows in on its place within GROW_SECONDS; big groups start staggered.

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Real := preload("res://prototypes/infantry/r5/r5_army_real.gd")
const Figures := preload("res://prototypes/infantry/r5/r5_army_figures.gd")
const Links := preload("res://prototypes/infantry/r5/r5_army_links.gd")
const Frame := preload("res://prototypes/infantry/r5/r5_army_frame.gd")
const Blow := preload("res://prototypes/infantry/r5/r5_army_blow.gd")

const DT := Real.DT
const CAPACITY := Rules.CAPACITY
## The last of a big group starts growing this long after the first.
const STAGGER_SECONDS := 0.2
const STAGGER_PER_FIGURE := 0.01
## Longest frame that is played in full; a longer one slows the army down instead.
const LONGEST_FRAME := 0.1

## Where the squad belongs. A scenario sets it and the squad slides there at Real.slide_speed, up to
## the lane limit; the thumb moves it with push().
var target_x: float = 0.0
## Metres per second the ground moves towards the camera, which carries the fallen away.
var ground_speed: float = 0.0
## C2 and C4 only. True: near a wall the drawn soldiers crowd evenly towards the middle. False:
## they are clamped to the wall like the real ones, where some stand inside each other.
var squeeze_inward: bool = true

## What to draw this frame.
var frame: Frame
## The real soldiers, and how to mark the ones that fall.
var real: Real
## The bodies on the ground are here: fall_x, fall_z, fall_id, fall_time, 0 .. fall_count - 1.
var figures: Figures

var _links: Links
## For how bodies are thrown. Its own numbers, so a throw never changes who falls next.
var _dice := RandomNumberGenerator.new()
var _seed: int
var _mode: Rules.Mode = Rules.Mode.C2
var _c4_spread: float = Rules.C4_SPREAD
var _clock: float = 0.0
var _spacing: float = 1.0
var _shift: float = 0.0
## Share of refilled losses not yet shown as a fallen figure.
var _unseen: float = 0.0
var _lost_x := PackedFloat32Array()
var _lost_z := PackedFloat32Array()


func _init(rng_seed: int = 1) -> void:
	_seed = rng_seed
	real = Real.new(rng_seed)
	figures = Figures.new()
	_links = Links.new(figures, real)
	frame = Frame.new(figures, real)


## Starts afresh with n soldiers standing in formation in the middle of the lane.
func reset(n: int) -> void:
	real.clear()
	figures.clear()
	_links.clear()
	_dice.seed = _seed
	frame.go()
	target_x = 0.0
	_clock = 0.0
	frame.put_squad(0.0)
	_unseen = 0.0
	real.add(n)
	_army_changed(true)
	_fill(0.0)
	figures.age.fill(Frame.GROW_SECONDS)
	_fill(0.0)


## The thumb moved: the squad goes along at once, however fast, but not past `limit`, or the way
## back would first use up what the thumb overshot.
func push(lateral: float, limit: float) -> void:
	var to := clampf(target_x + lateral, -limit, limit)
	real.push(to - target_x)
	target_x = to


func mode() -> Rules.Mode:
	return _mode


## Eases over: figures walk from where they stand to their new places; those no longer needed
## shrink away, missing ones grow in.
func set_mode(new_mode: Rules.Mode) -> void:
	if new_mode == _mode:
		return
	var from_places := _mode == Rules.Mode.BASELINE
	_mode = new_mode
	frame.go()
	# Losses since the last frame may have moved soldiers to another index.
	frame.place_real(_clock / DT)
	if new_mode == Rules.Mode.BASELINE:
		_to_own_places()
	elif from_places:
		_to_grid()
	_army_changed(true)


## Spacing of a C4 squad of up to 30 (Rules.C4_SPREADS), eased like a change of mode.
func set_c4_spread(spread: float) -> void:
	_c4_spread = spread
	_army_changed(false)


## Extra spacing at the current size.
func spread() -> float:
	match _mode:
		Rules.Mode.C2:
			return Rules.small_spread(real_count(), Rules.C2_SPREAD)
		Rules.Mode.C4:
			return Rules.small_spread(real_count(), _c4_spread)
	return 1.0


func real_count() -> int:
	return real.soldiers.count


## How far the real soldiers reach: x the furthest from the lane's middle, y behind the front line.
## The game's camera frames this (BattleView).
func extent() -> Vector2:
	var so := real.soldiers
	var half := 0.0
	var rear := 0.0
	for i in so.count:
		half = maxf(half, absf(so.pos_x[i]))
		rear = maxf(rear, so.pos_z[i])
	return Vector2(half, rear)


## Position in the frame's arrays of the figure that stands for real soldier i: its shots leave from
## that figure's muzzle.
func figure_of(i: int) -> int:
	return real.link[i]


## Soldiers beyond a full field wait in the reserve and take the places of the fallen, as in the
## game outside the boss fight.
func add(n: int) -> void:
	# The newcomers' places must be free.
	frame.go()
	real.add(n)
	_army_changed(true)


func set_reserve(n: int) -> void:
	real.state.reserve_by_type[real.state.battle.squad_unit] = n


## Losses: mark soldiers with one of real.pick_...(), then call bury(). For each the figure that
## stands for it goes down as long as fewer figures are due; otherwise it only shows a hit.
## With a `blow` the bodies are thrown clear of the boss and the figures left hold still a moment
## before they close up. BASELINE stays the game's picture: there they close up at once.
func bury(blow: Blow = null) -> void:
	var so := real.soldiers
	var touched := PackedInt32Array()
	_lost_x.clear()
	_lost_z.clear()
	for i in range(so.count - 1, -1, -1):
		if so.hp[i] > 0.0:
			continue
		var slot := real.link[i]
		if real.refill(i):
			_show_refill(figures.slot_figure[slot])
			continue
		touched.append(slot)
		_lost_x.append(so.pos_x[i])
		_lost_z.append(so.pos_z[i])
		figures.detach(slot, i)
		var moved := real.remove(i)
		if moved != i:
			figures.replace(real.link[i], moved, i)
	if touched.is_empty():
		return
	if blow == null:
		_let_fall(touched, figures.count - Rules.drawn_count(so.count, _mode))
	else:
		_strike_down(touched, figures.count - Rules.drawn_count(so.count, _mode), blow)
	_army_changed(false)
	if blow != null:
		frame.halt(Blow.HOLD_SECONDS, Vector2(_spacing, _shift))


## Plays `delta` seconds: whole steps of the game, then the figures.
func advance(delta: float) -> void:
	var span := minf(delta, LONGEST_FRAME)
	real.shot_count = 0
	_clock += span
	# The margin keeps a 60 FPS frame at exactly one step whatever the rounding.
	while _clock >= DT - 1e-6:
		_clock = maxf(_clock - DT, 0.0)
		real.step(target_x)
		frame.let_slide(real.pushed)
	figures.tick_leaving(span, ground_speed)
	_fill(span)


func _fill(delta: float) -> void:
	var alpha := _clock / DT
	frame.place_real(alpha)
	frame.follow_squad(alpha, delta, _mode == Rules.Mode.BASELINE)
	if _mode == Rules.Mode.BASELINE:
		frame.walk_to_soldiers(delta)
	else:
		frame.walk_to_slots(Vector2(_spacing, _shift), squeeze_inward, delta)
		_links.follow()
	frame.finish(delta)


## Every figure keeps the nearest of its soldiers and walks over to it; new figures grow in for the
## others.
func _to_own_places() -> void:
	_links.leave_nobody_idle()
	for slot in figures.count:
		var h := figures.slot_figure[slot]
		var own := figures.member(slot, 0)
		for k in range(1, figures.load[slot]):
			if _gap(h, figures.member(slot, k)) < _gap(h, own):
				own = figures.member(slot, k)
		_release(slot)
		figures.attach(slot, own)
		real.link[own] = slot
		figures.late[h] = 1


## The figures nearest the grid's places walk there, from the middle outwards; the rest leave.
func _to_grid() -> void:
	var points := Rules.points()
	var due := Rules.drawn_count(real_count(), _mode)
	var spacing := Rules.figure_spacing(real_count(), due, spread(), real.spacing())
	var shift := Rules.figure_shift(real_count(), due, spread(), real.spacing())
	var waiting := figures.slot_figure.slice(0, figures.count)
	for slot in figures.count:
		_release(slot)
	var chosen := PackedInt32Array()
	for slot in due:
		var at := points[slot] * spacing + Vector2(frame.squad_x, shift)
		var best := 0
		var nearest := INF
		for k in waiting.size():
			var h := waiting[k]
			var d := (figures.last_x[h] - at.x) ** 2 + (figures.last_z[h] - at.y) ** 2
			if d < nearest:
				nearest = d
				best = k
		chosen.append(waiting[best])
		waiting[best] = waiting[waiting.size() - 1]
		waiting.resize(waiting.size() - 1)
	for h in waiting:
		figures.fade(h, frame.squad_x)
	figures.arrange(chosen)


func _gap(h: int, soldier: int) -> float:
	return (
		Vector2(
			figures.last_x[h] - frame.real_x[soldier], figures.last_z[h] - frame.real_z[soldier]
		)
		. length_squared()
	)


func _army_changed(grown: bool) -> void:
	real.settle_formation()
	var n := real_count()
	var due := Rules.drawn_count(n, _mode)
	_spacing = Rules.figure_spacing(n, due, spread(), real.spacing())
	_shift = Rules.figure_shift(n, due, spread(), real.spacing())
	_let_appear(due - figures.count)
	if n == 0:
		return
	if _mode == Rules.Mode.BASELINE:
		_links.pair_up()
	else:
		_links.settle(_spacing, _shift, grown)


func _let_appear(fresh: int) -> void:
	for k in fresh:
		figures.appear(minf(k * STAGGER_PER_FIGURE, STAGGER_SECONDS * k / fresh))


## A fallen soldier replaced on the spot. Few enough of them fall visibly to keep the figures'
## share of the army; the replacement grows in on the same place.
func _show_refill(h: int) -> void:
	_unseen += float(figures.count) / float(real_count())
	if _unseen >= 1.0 - 1e-4:
		_unseen -= 1.0
		figures.drop_body(h)
		figures.renew(h)
	else:
		figures.hit[h] = 0.0


## `due` figures go down: first those left without any soldier, then others that lost one, then,
## when several of the dead shared a figure, the nearest standing ones.
func _let_fall(touched: PackedInt32Array, due: int) -> void:
	var left := due
	for load in Rules.MAX_LOAD:
		for slot in touched:
			if left > 0 and figures.slot_figure[slot] >= 0 and figures.load[slot] == load:
				_fall(slot)
				left -= 1
	_let_others_fall(left)
	_close_up(touched, due, false)


## The same for a blow: those nearest to where it struck, or a few whose soldiers live would stand
## on inside the boss.
func _strike_down(touched: PackedInt32Array, due: int, blow: Blow) -> void:
	var nearest: Array[Vector2] = []
	for slot in touched:
		var h := figures.slot_figure[slot]
		var entry := Vector2(blow.depth_of(figures.last_x[h], figures.last_z[h]), slot)
		if not nearest.has(entry):
			nearest.append(entry)
	nearest.sort()
	var struck := mini(due, nearest.size())
	for k in struck:
		_fall(int(nearest[k].y))
	_let_others_fall(due - struck)
	_close_up(touched, due, _mode != Rules.Mode.BASELINE)
	blow.throw(figures, due, frame.squad_x, real.edge(), _dice)


func _let_others_fall(left: int) -> void:
	for k in left:
		var i := k % _lost_x.size()
		_fall(_nearest_standing(_lost_x[i], _lost_z[i]))


## Shows the hit on those who still stand and fills the holes of `due` fallen: neighbours step in,
## or, anew, the rows form up from the front.
func _close_up(touched: PackedInt32Array, due: int, anew: bool) -> void:
	for slot in touched:
		if figures.slot_figure[slot] >= 0:
			figures.hit[figures.slot_figure[slot]] = 0.0
	var before := figures.count
	if _mode == Rules.Mode.BASELINE:
		figures.pack(before - due)
		for slot in figures.count:
			real.link[figures.member(slot, 0)] = slot
		return
	if anew:
		figures.form_up(before - due)
	else:
		figures.close_ranks(before - due)
	for slot in range(figures.count, before):
		_release(slot)


func _fall(slot: int) -> void:
	figures.drop_body(figures.slot_figure[slot])
	figures.vacate(slot)


## The soldiers of a slot wait for another one; _army_changed() finds it.
func _release(slot: int) -> void:
	for k in figures.load[slot]:
		real.link[figures.member(slot, k)] = Figures.NOBODY
	figures.load[slot] = 0


func _nearest_standing(x: float, z: float) -> int:
	var best := Figures.NOBODY
	var nearest := INF
	for slot in figures.count:
		var h := figures.slot_figure[slot]
		if h == Figures.NOBODY:
			continue
		var d := (figures.last_x[h] - x) ** 2 + (figures.last_z[h] - z) ** 2
		if d < nearest:
			nearest = d
			best = slot
	return best
