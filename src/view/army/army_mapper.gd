class_name ArmyMapper
extends RefCounted
## Up to 300 real soldiers shown by at most 150 figures (P4-A6.1, ARCHITECTURE.md 6.1). Reads the
## world once a frame, keeps every real soldier linked to a figure of its own type, and turns gains
## and losses into figures that grow in, fall, are seen to be hit, or step up into a gap. Whoever
## is not concerned stays where he is. Presentation only: nothing here is written to the sim.
##
## update() once a frame, then draw `frame`.

const NOBODY := ArmyFigures.NOBODY
## The last of a big group starts growing this long after the first.
const STAGGER_SECONDS := 0.2
const STAGGER_PER_FIGURE := 0.01
## How far behind their places newcomers come in from: a gate's or the reserve's, and the
## emergency reinforcement, which must be seen to march in.
const FROM_REAR := 0.5
const RESCUE_FROM_REAR := 3.5
## From this share of the figures on, a blow has torn whole rows out and everybody forms up anew;
## fewer gaps are closed by their neighbours.
const TORN := 0.2


## What the frame's events say about how a change came about. A loss without a cue is complete too,
## only plainer.
class Cue:
	extends RefCounted
	## The boss's attack that landed, or null.
	var blow: ArmyBlow = null
	## The emergency reinforcement arrived.
	var rescue: bool = false


var rules: ArmyRules
var roster: ArmyRoster
var figures: ArmyFigures
var bodies: ArmyBodies
var frame: ArmyFrame

var _links: ArmyLinks
var _gap: float = 1.0
var _shift: float = 0.0
## Share of refilled losses not yet shown as a fallen figure.
var _unseen: float = 0.0
## The wall's push on the squad in the last step, metres, and how much of it has been drawn.
var _push: float = 0.0
var _push_shown: float = 0.0
var _seen_step: int = -1
var _seen_squad_x: float = 0.0
## Slots that lost soldiers in this change, and per type how many were lost.
var _touched := PackedInt32Array()
var _lost := PackedInt32Array()
var _lost_x := PackedFloat32Array()
var _lost_z := PackedFloat32Array()
## By slot: 1 for a figure that fires in this frame.
var _fires := PackedByteArray()


func _init(army_rules: ArmyRules) -> void:
	rules = army_rules
	roster = ArmyRoster.new(rules)
	figures = ArmyFigures.new(rules.grid)
	bodies = ArmyBodies.new()
	frame = ArmyFrame.new(figures, rules)
	_links = ArmyLinks.new(figures, roster, rules.grid)
	_fires.resize(ArmyGrid.CAPACITY)


## A new run: its first squad stands there from the start instead of growing in.
func bind(world: SimWorld) -> void:
	roster.clear()
	figures.clear()
	bodies.clear()
	frame.clear()
	_links.clear()
	_unseen = 0.0
	_push = 0.0
	_push_shown = 0.0
	_seen_step = world.step_index
	_seen_squad_x = world.squad_x
	frame.put_squad(world.squad_x)
	update(world, 1.0, 0.0, 0.0, null)
	figures.age.fill(ArmyFrame.GROW_SECONDS)
	frame.fill(bodies, 0.0)


## `alpha` as in BattleView.render(); `delta` seconds of the run have passed and the ground has
## moved `ground` metres towards the camera.
func update(world: SimWorld, alpha: float, delta: float, ground: float, cue: Cue) -> void:
	_follow_squad(world, alpha, delta)
	bodies.tick(delta, ground)
	if roster.sync(world):
		_change(cue, world.phase == SimWorld.Phase.BOSS)
	# Whatever is still crossed when they set out stays so: nobody changes his mind on the way.
	if frame.hold > 0.0:
		figures.untangle()
	frame.walk(_gap, _shift, delta)
	_links.follow(delta)
	frame.fill(bodies, delta)


## The slots whose figures stand for shots, each once: for every shot (x, z, unit type) the nearest
## one of its type. squad_x is the real squad's middle. Called with up to 300 shots in a frame, so
## it ends as soon as every figure fires.
func shooters(shots: PackedVector3Array, squad_x: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if figures.count == 0:
		return out
	_fires.fill(0)
	var strip := frame.wall_strip(_gap)
	for shot in shots:
		# Undo the squeeze at a wall (ArmyFrame.walk).
		var at := shot.x
		if at > strip.y:
			at += at - strip.y
		elif at < strip.x:
			at += at - strip.x
		var slot := _links.nearest(at - squad_x, shot.y, int(shot.z))
		if slot == NOBODY or _fires[slot] == 1:
			continue
		_fires[slot] = 1
		out.append(slot)
		if out.size() == figures.count:
			break
	return out


## Metres between each real soldier and the figure that stands for it, by roster index (tests and
## the measuring tools).
func errors() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in roster.count:
		var h := figures.slot_figure[roster.link[i]]
		var from := Vector2(roster.x[i], roster.z[i])
		out.append(from.distance_to(Vector2(figures.last_x[h], figures.last_z[h])))
	return out


## Where the squad's middle is drawn, and how much of its way the wall pushed it: an army that
## grows at the wall loses reach (SquadSim.lane_limit).
func _follow_squad(world: SimWorld, alpha: float, delta: float) -> void:
	var pushed := 0.0
	if world.step_index != _seen_step:
		pushed = _push - _push_shown
		_push = 0.0
		_push_shown = 0.0
		_seen_step = world.step_index
		if absf(world.squad_x) < absf(_seen_squad_x):
			var over := absf(_seen_squad_x) - world.squad_reach
			over = clampf(over, 0.0, absf(world.squad_x - _seen_squad_x))
			var push := -signf(_seen_squad_x) * over
			if absf(world.prev_squad_x) > world.squad_reach + 1e-4:
				_push = push
			else:
				# Several steps in this frame, and an earlier one did it: the place drawn from is
				# already the pushed one.
				pushed += push
		_seen_squad_x = world.squad_x
	pushed += _push * alpha - _push_shown
	_push_shown = _push * alpha
	frame.slide_to(lerpf(world.prev_squad_x, world.squad_x, alpha), pushed, delta)


func _change(cue: Cue, boss_fight: bool) -> void:
	_mourn(boss_fight)
	var blow := cue.blow if cue != null else null
	var fallen := _lose(blow)
	_show_hits(blow)
	var n := roster.count
	var due := ArmyGrid.drawn_count(n)
	var standing := figures.per_type(rules.types())
	var shares := ArmyRules.apportion(roster.per_type(), due, standing)
	var gone := 0
	for type in rules.types():
		gone += _let_go(type, standing[type] - shares[type])
	_gap = rules.grid.gap(n)
	_shift = rules.grid.shift(n)
	var blown := blow != null and fallen > 0
	if blown and fallen >= TORN * (fallen + figures.standing()):
		figures.form_up(rules.bands(due, shares))
	else:
		figures.refit(rules.bands(due, shares))
	_let_appear(cue != null and cue.rescue)
	_links.settle(_gap, _shift)
	frame.go()
	if blown:
		var first := bodies.count - gone - fallen
		blow.throw(bodies, first, fallen, frame.squad_x, _half_width(), rules.edge[0])
		frame.halt(ArmyBlow.HOLD_SECONDS)


## The losses alone, as if nobody had come at the same time: as many figures of each type go down
## as the survivors no longer need, but never more than soldiers of that type died. Returns how
## many bodies lie there.
func _lose(blow: ArmyBlow) -> int:
	var left := roster.survivors()
	var n := 0
	for k in left:
		n += k
	var standing := figures.per_type(rules.types())
	var shares := ArmyRules.apportion(left, ArmyGrid.drawn_count(n), standing)
	var fallen := 0
	for type in rules.types():
		var fall := clampi(standing[type] - shares[type], 0, _lost[type])
		fallen += _let_fall(type, fall, blow)
	return fallen


## Takes stock of who left. Before the boss fight the sim puts a reserve soldier on a fallen one's
## place at once: that one goes on with the same figure.
func _mourn(boss_fight: bool) -> void:
	_touched.clear()
	_lost_x.clear()
	_lost_z.clear()
	_lost.resize(rules.types())
	_lost.fill(0)
	for k in roster.gone_slot.size():
		var slot := roster.gone_slot[k]
		var heir := roster.gone_heir[k]
		if heir != NOBODY and not boss_fight:
			roster.link[heir] = slot
			_show_refill(figures.slot_figure[slot])
			continue
		_touched.append(slot)
		_lost_x.append(roster.gone_x[k])
		_lost_z.append(roster.gone_z[k])
		_lost[roster.gone_type[k]] += 1
		figures.load[slot] -= 1


## Few enough refilled losses fall visibly to keep the figures' share of the army; the replacement
## grows in on the same place. The others show a hit.
func _show_refill(h: int) -> void:
	_unseen += float(figures.count) / maxi(roster.count, 1)
	# Two who shared this figure fell at once: the man who has just stepped in cannot fall too. The
	# next loss shows it.
	if figures.age[h] <= 0.0:
		return
	if _unseen >= 1.0 - 1e-4:
		_unseen -= 1.0
		bodies.take(figures, h, true)
		figures.renew(h, 0.0, FROM_REAR)
	else:
		figures.hit[h] = 0.0


## Who lost a soldier and still stands is seen to be hit; after a blow, who stands where it struck,
## since a figure may stand most of a metre from its soldier and the warned area is there to see.
func _show_hits(blow: ArmyBlow) -> void:
	if blow == null:
		for slot in _touched:
			if figures.slot_figure[slot] != NOBODY:
				figures.hit[figures.slot_figure[slot]] = 0.0
		return
	if _touched.is_empty():
		return
	for slot in figures.count:
		var h := figures.slot_figure[slot]
		if h != NOBODY and blow.hits(figures.last_x[h], figures.last_z[h]):
			figures.hit[h] = 0.0


## `due` figures of a type go down. By a blow, those in the warned area, from where it struck on
## (ArmyBlow.rank); otherwise first those left without any soldier, then others that lost one, and
## when several of the dead shared a figure, the nearest standing ones.
func _let_fall(type: int, due: int, blow: ArmyBlow) -> int:
	if due == 0:
		return 0
	var order: Array[Vector2] = []
	for slot in _touched if blow == null else PackedInt32Array(range(figures.count)):
		var h := figures.slot_figure[slot]
		if h == NOBODY or figures.kind[h] != type:
			continue
		var rank := float(figures.load[slot])
		if blow != null:
			rank = blow.rank(figures.last_x[h], figures.last_z[h])
		var entry := Vector2(rank, slot)
		# Several of the dead may have shared a slot.
		if blow != null or not order.has(entry):
			order.append(entry)
	order.sort()
	var struck := mini(due, order.size())
	var fallen := 0
	for k in struck:
		fallen += _fall(int(order[k].y))
	for k in due - struck:
		var i := k % _lost_x.size()
		fallen += _fall(_nearest_standing(_lost_x[i], _lost_z[i], type))
	return fallen


func _fall(slot: int) -> int:
	var body := bodies.take(figures, figures.slot_figure[slot], true)
	figures.vacate(slot)
	return body


## Nobody died, but the type's share of the figures shrank by n: the outermost shrink away.
## Returns how many of them can be seen doing so.
func _let_go(type: int, n: int) -> int:
	var made := 0
	var slot := figures.count - 1
	while n > 0:
		var h := figures.slot_figure[slot]
		if h != NOBODY and figures.kind[h] == type:
			made += bodies.take(figures, h, false)
			figures.vacate(slot)
			n -= 1
		slot -= 1
	return made


func _let_appear(rescue: bool) -> void:
	var fresh := 0
	for slot in figures.count:
		fresh += int(figures.slot_figure[slot] == NOBODY)
	var k := 0
	for slot in figures.count:
		if figures.slot_figure[slot] != NOBODY:
			continue
		var wait := minf(k * STAGGER_PER_FIGURE, STAGGER_SECONDS * k / fresh)
		figures.appear(slot, wait, RESCUE_FROM_REAR if rescue else FROM_REAR)
		k += 1


func _nearest_standing(x: float, z: float, type: int) -> int:
	var best := NOBODY
	var nearest := INF
	for slot in figures.count:
		var h := figures.slot_figure[slot]
		if h == NOBODY or figures.kind[h] != type:
			continue
		var d := (figures.last_x[h] - x) ** 2 + (figures.last_z[h] - z) ** 2
		if d < nearest:
			nearest = d
			best = slot
	return best


## How far the standing figures reach to either side of the squad's middle.
func _half_width() -> float:
	var out := 0.0
	for slot in figures.count:
		var h := figures.slot_figure[slot]
		if figures.age[h] > 0.0:
			out = maxf(out, absf(figures.last_x[h] - frame.squad_x))
	return out
