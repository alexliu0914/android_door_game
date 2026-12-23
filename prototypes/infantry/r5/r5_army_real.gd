extends RefCounted
## The real soldiers of the prototype: the game's own SimState moved by the game's own formation,
## walking, wall squeeze and lane limit (Formation, SquadSim, ArmyOps, BossStrike), without
## enemies, gates or a boss. Nothing here is written to the game; the state belongs to the
## prototype alone. link[i] says which figure slot soldier i belongs to and follows it through the
## store's swap-removes.

const DT := SimState.DT
## Nearest the lane's middle line a front contact is looked for, in metres to either side.
const CONTACT_HALF_WIDTH := 0.25
## Irrational step for the head start of each soldier's first shot, by its number.
const SHOT_STEP := 0.7548776662

var state: SimState
var soldiers: SoldierStore
## Slot of the figure standing for each soldier, by store index; -1 only while a change is being
## worked out.
var link := PackedInt32Array()
## Fastest a scenario moves the squad to its target, in metres per second (InputAdapter.key_speed).
## The thumb is not held back by it: see push().
var slide_speed: float = 8.0
## Metres the thumb moved the squad in the last step.
var pushed: float = 0.0
var firing: bool = true
## Everybody shoots at the same moment; set with set_volley().
var volley: bool = false
## Soldiers that fired since the caller last cleared the count.
var shots := PackedInt32Array()
var shot_count: int = 0

var _due: float = 0.0
var _input := SimInput.new()
var _rng := RandomNumberGenerator.new()
var _seed: int


func _init(rng_seed: int) -> void:
	_seed = rng_seed
	state = SimState.new(RunConfig.new(rng_seed), DataRegistry.load_dir())
	soldiers = state.soldiers
	link.resize(SoldierStore.CAPACITY)
	link.fill(-1)
	shots.resize(SoldierStore.CAPACITY * 8)


## An empty field with the squad in the middle; the same calls after it give the same army.
func clear() -> void:
	while soldiers.count > 0:
		remove(soldiers.count - 1)
	soldiers.next_ident = 1
	state.reserve_by_type.fill(0)
	state.squad_x = 0.0
	state.prev_squad_x = 0.0
	pushed = 0.0
	_due = 0.0
	shot_count = 0
	_rng.seed = _seed


func spacing() -> float:
	return state.battle.formation_spacing


func walk_speed() -> float:
	return state.battle.formation_move_speed


## Where a soldier's middle may go at most, either side of the lane.
func edge() -> float:
	return state.half_lane() - state.unit_radius[state.battle.squad_unit]


## The thumb moved the squad by this much: all of it goes into the next step, as in the game.
func push(lateral: float) -> void:
	_due += lateral


## One step of the game's step 2 (SquadSim), then the fire timers as in WeaponSim.
func step(target_x: float) -> void:
	var reach := slide_speed * DT
	pushed = _due
	_due = 0.0
	_input.lateral = pushed + clampf(target_x - state.squad_x - pushed, -reach, reach)
	SquadSim.run(state, _input)
	state.events.clear()
	if firing:
		_fire()


func add(n: int) -> void:
	var first := soldiers.count
	ArmyOps.add_soldiers(state, state.battle.squad_unit, n)
	for i in range(first, soldiers.count):
		link[i] = -1
	_wind_timers(first)


## Takes soldier i away; the last one moves into its place. Returns the index that moved, or i.
func remove(i: int) -> int:
	var last := soldiers.count - 1
	soldiers.remove(i)
	link[i] = link[last]
	link[last] = -1
	state.formation_dirty = true
	return last


## The game lets every newcomer shoot at once, which keeps a squad that arrived together firing
## together. Here each has its own head start instead, or the first one's time for volleys.
func set_volley(on: bool) -> void:
	if on == volley:
		return
	volley = on
	_wind_timers(0)


func _wind_timers(first: int) -> void:
	var cooldown := state.unit_cooldown[state.battle.squad_unit]
	for i in range(first, soldiers.count):
		var own := cooldown * fposmod(soldiers.ident[i] * SHOT_STEP, 1.0)
		soldiers.fire_timer[i] = soldiers.fire_timer[0] if volley else own


## As CleanupSim does while the reserve lasts: a new soldier on the fallen one's place. It goes on
## in the fallen one's firing rhythm, where the game's would shoot at once.
func refill(i: int) -> bool:
	var type := ArmyOps.take_refill(state, soldiers.type_id[i])
	if type < 0:
		return false
	soldiers.hp[i] = state.registry.units[type].hp
	soldiers.renew(i)
	return true


## New slots at once rather than on the next step, so figures and soldiers always agree.
func settle_formation() -> void:
	if state.formation_dirty:
		Formation.relayout(state, soldiers.count)


## Marks up to n soldiers struck from ahead: each time the foremost one at a random place across
## the squad.
func pick_front(n: int) -> void:
	for k in mini(n, _alive()):
		var x := soldiers.pos_x[_random_alive()]
		var best := -1
		for i in soldiers.count:
			if soldiers.hp[i] <= 0.0 or absf(soldiers.pos_x[i] - x) > CONTACT_HALF_WIDTH:
				continue
			if best < 0 or soldiers.pos_z[i] < soldiers.pos_z[best]:
				best = i
		if best >= 0:
			soldiers.hp[best] = 0.0


func pick_scattered(n: int) -> void:
	for k in mini(n, _alive()):
		soldiers.hp[_random_alive()] = 0.0


func pick_ident(ident: int) -> void:
	for i in soldiers.count:
		if soldiers.ident[i] == ident:
			soldiers.hp[i] = 0.0


## A charge down a strip `width` across at x, or a jump landing in a circle, by the game's rule:
## at most `ratio` of the field, front rows or nearest first (BossStrike). Returns how many fall.
func pick_strip(x: float, width: float, ratio: float) -> int:
	return _strike(BossAttack.Kind.CHARGE, x, 0.0, width, ratio)


func pick_circle(x: float, z: float, radius: float, ratio: float) -> int:
	return _strike(BossAttack.Kind.JUMP, x, z, radius, ratio)


## The rows nearest the front inside a rectangle that reaches from `near` back to `far`.
func pick_rect(x: float, width: float, near: float, far: float, ratio: float) -> int:
	var hit: Array[int] = []
	for i in soldiers.count:
		if BossStrike.in_rect(state, i, x, width * 0.5, near, far):
			hit.append(i)
	hit.sort_custom(func(a: int, b: int) -> bool: return soldiers.pos_z[a] < soldiers.pos_z[b])
	var most := mini(hit.size(), maxi(1, floori(soldiers.count * ratio)))
	for k in most:
		soldiers.hp[hit[k]] = 0.0
	return most


func _strike(kind: BossAttack.Kind, x: float, z: float, size: float, ratio: float) -> int:
	state.boss_attack_kind = kind
	state.boss_target_x = x
	state.boss_target_z = z
	state.boss_strip = size
	state.boss_hit_ratio = ratio
	return BossStrike.land(state)


func _alive() -> int:
	var n := 0
	for i in soldiers.count:
		n += int(soldiers.hp[i] > 0.0)
	return n


func _random_alive() -> int:
	var i := _rng.randi_range(0, soldiers.count - 1)
	while soldiers.hp[i] <= 0.0:
		i = (i + 1) % soldiers.count
	return i


func _fire() -> void:
	var timer := soldiers.fire_timer
	var types := soldiers.type_id
	var cooldown := state.unit_cooldown
	var rate := ArmyOps.spd_factor(state)
	for i in soldiers.count:
		var t := timer[i] - DT
		if t <= 0.0:
			if shot_count < shots.size():
				shots[shot_count] = i
				shot_count += 1
			t = maxf(t + cooldown[types[i]] / rate, 0.0)
		timer[i] = t
