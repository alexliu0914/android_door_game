class_name Bot
extends RefCounted
## A scripted player for headless playtests (TEST_PLAN.md section 4). A bot only reads SimWorld's
## public properties and writes a SimInput, exactly like the touch adapter, so the sim cannot tell
## it apart from a person. Subclasses pick where the squad should go; this class moves it there
## no faster than a finger would and keeps the shared reading of the world.

## Metres per second the squad may move sideways: crossing the 9 m lane takes about a second.
const MAX_SPEED := 8.0
## Lane columns the enemy-density search looks at.
const AIM_STEP := 0.5
## Half-width of the band in front of the squad that counts as "in the line of fire".
const FIRE_BAND := 1.0
## Clearance kept between the squad and a warned boss strip.
const DODGE_MARGIN := 0.3

var registry: DataRegistry
## False for the no-dodge control (BotRunner.NO_DODGE): warned boss attacks are ignored.
var dodges := true


func _init(p_registry: DataRegistry) -> void:
	registry = p_registry


## Fills `input` for the next step.
func decide(world: SimWorld, input: SimInput) -> void:
	input.clear_commands()
	var target := BotLane.clear_of_spikes(world, choose_x(world))
	var step := MAX_SPEED * SimWorld.DT
	input.lateral = clampf(target - world.squad_x, -step, step)


## Where the squad centre should head now. Subclasses override.
func choose_x(world: SimWorld) -> float:
	return world.squad_x


## Half-width of the formation as it stands.
static func extent(world: SimWorld) -> float:
	var e := 0.0
	for x in world.soldier_x:
		e = maxf(e, absf(x - world.squad_x))
	return e + 0.2


## Gate indices of the row that will reach the squad next, or empty.
static func next_row(world: SimWorld) -> PackedInt32Array:
	var out := PackedInt32Array()
	var zs := world.gate_z
	var best := -INF
	var row := -1
	for i in world.gate_count:
		if zs[i] > best:
			best = zs[i]
			row = world.gate_row[i]
	for i in world.gate_count:
		if world.gate_row[i] == row:
			out.append(i)
	return out


## Squad centre that takes the gate centred at `centre` (GateSim.pick): the centre itself, or, once
## the formation is as wide as a gate, the same place within the squad's reach (squeeze included).
static func squad_x_for_gate(world: SimWorld, centre: float, gate_width: float) -> float:
	if extent(world) < gate_width:
		return centre
	return clampf(centre / (world.lane_width * 0.5), -1.0, 1.0) * world.squad_reach


## The expected share of extra power a gate gives as it stands now (GAME_BALANCE 5.1), from what
## a player can see on it. Unbroken seals count only if the army can break them on the way in.
func gate_value(world: SimWorld, i: int, value: float = NAN) -> float:
	var field := maxf(float(world.soldier_count), 1.0)
	if is_nan(value):
		value = world.gate_value[i]
	var v := 0.0
	match world.gate_effect[i]:
		GateEffect.Kind.COUNT:
			v = value / field
		GateEffect.Kind.UNIT:
			v = value * _dps_ratio(world.gate_unit[i]) / field
		GateEffect.Kind.MULTIPLY:
			v = value - 1.0
		GateEffect.Kind.ATK:
			v = value / (1.0 + world.atk_bonus)
		GateEffect.Kind.SPD:
			v = value / (1.0 + world.spd_bonus)
		GateEffect.Kind.RANGE:
			v = 0.1
		GateEffect.Kind.DIVIDE:
			v = value / field if value > -0.5 else -(1.0 - 1.0 / (1.0 - roundf(value)))
	if world.gate_seal_hp[i] > 0.0 and not _can_break(world, i):
		return minf(v, 0.0) - 0.01
	return v


## Squad x that avoids the warned boss attack best, or NAN when none is coming. A warned area
## stays dangerous until the attack has landed, not only while it is shown. Only what the warning
## shows is used: its place, size, the share it may take and the time left.
func dodge_x(world: SimWorld) -> float:
	var boss := world.boss
	if not dodges or not boss.active:
		return NAN
	var warned := boss.state == BossSim.State.TELEGRAPH
	match boss.attack_kind:
		BossAttack.Kind.CHARGE:
			if warned or boss.state == BossSim.State.CHARGE:
				return _strip_dodge_x(world)
		BossAttack.Kind.JUMP:
			if warned or boss.state == BossSim.State.JUMP:
				return _circle_dodge_x(world)
		BossAttack.Kind.SMASH:
			if warned:
				return _rect_dodge_x(world)
	return NAN


## Clears the strip with the most room.
static func _strip_dodge_x(world: SimWorld) -> float:
	var boss := world.boss
	var e := extent(world)
	# Squeezing against the wall lets the centre go further out, as in squad_x_for_gate.
	var limit := world.squad_reach
	var clear := boss.strip_width * 0.5 + e + DODGE_MARGIN
	var left := clampf(boss.target_x - clear, -limit, limit)
	var right := clampf(boss.target_x + clear, -limit, limit)
	var left_gap := absf(left - boss.target_x)
	var right_gap := absf(right - boss.target_x)
	if is_equal_approx(left_gap, right_gap):
		return left if absf(left - world.squad_x) < absf(right - world.squad_x) else right
	return left if left_gap > right_gap else right


## A wide army cannot always leave the circle, so this weighs every squad position it can still
## reach before the landing by the soldiers it would lose there (each soldier's own place, not the
## squad centre), and takes the one losing fewest; ties go to the most room, then the nearest.
func _circle_dodge_x(world: SimWorld) -> float:
	var boss := world.boss
	var centre := Vector2(boss.target_x, boss.target_z)
	var radius := boss.jump_radius + _unit_radius() + DODGE_MARGIN
	var xs := world.soldier_x
	var zs := world.soldier_z
	# Only the landing counts, so the flight is time to move too.
	var flight := boss.jump_airtime * (1.0 - boss.jump_progress)
	return _best_spot(
		world,
		boss.telegraph_left + flight,
		func(shift: float) -> Vector2: return _circle_score(xs, zs, shift, centre, radius)
	)


## The smash's rectangle, like the circle: only sideways moves get out of it, and a wide army may
## only get part of itself out, so every reachable position is weighed by what it would lose.
func _rect_dodge_x(world: SimWorld) -> float:
	var boss := world.boss
	var margin := _unit_radius() + DODGE_MARGIN
	var half := boss.smash_width * 0.5 + margin
	var near := boss.target_z - margin
	var far := boss.target_z + boss.smash_depth + margin
	var cx := boss.target_x
	var xs := world.soldier_x
	var zs := world.soldier_z
	return _best_spot(
		world,
		boss.telegraph_left,
		func(shift: float) -> Vector2:
			return _rect_score(xs, zs, shift, cx, half, Vector2(near, far))
	)


## The squad x within reach of `seconds` of moving that loses fewest (score(shift) gives the
## soldiers inside and the room left), capped by the attack's share; ties to more room, then less
## to move.
func _best_spot(world: SimWorld, seconds: float, score: Callable) -> float:
	var speed := minf(MAX_SPEED, registry.battle.formation_move_speed)
	var reach := speed * seconds
	var cap := maxi(1, floori(world.soldier_x.size() * world.boss.attack_hit_ratio + 1e-6))
	var limit := world.squad_reach
	var best_x := world.squad_x
	var here: Vector2 = score.call(0.0)
	var best := Vector3(mini(int(here.x), cap), here.y, 0.0)
	var x := -limit
	while x <= limit + 1e-4:
		if absf(x - world.squad_x) <= reach:
			var s: Vector2 = score.call(x - world.squad_x)
			var option := Vector3(mini(int(s.x), cap), s.y, absf(x - world.squad_x))
			if _better(option, best):
				best = option
				best_x = x
		x += AIM_STEP * 0.5
	return best_x


func _unit_radius() -> float:
	return registry.units[registry.battle.squad_unit].radius


## Soldiers inside the rectangle with the squad shifted by `shift`, and the sideways room the
## nearest one inside the rectangle's depth has (negative when inside).
static func _rect_score(
	xs: PackedFloat32Array,
	zs: PackedFloat32Array,
	shift: float,
	cx: float,
	half: float,
	z_span: Vector2
) -> Vector2:
	var inside := 0
	var room := INF
	for i in xs.size():
		if zs[i] < z_span.x or zs[i] > z_span.y:
			continue
		var d := absf(xs[i] + shift - cx) - half
		inside += 1 if d <= 0.0 else 0
		room = minf(room, d)
	return Vector2(inside, room)


## Soldiers inside the circle with the squad shifted by `shift`, and the room the nearest one has.
static func _circle_score(
	xs: PackedFloat32Array, zs: PackedFloat32Array, shift: float, centre: Vector2, radius: float
) -> Vector2:
	var inside := 0
	var room := INF
	for i in xs.size():
		var d := Vector2(xs[i] + shift, zs[i]).distance_to(centre) - radius
		inside += 1 if d <= 0.0 else 0
		room = minf(room, d)
	return Vector2(inside, room)


## Fewer lost, then more room, then less to move.
static func _better(a: Vector3, b: Vector3) -> bool:
	if a.x != b.x:
		return a.x < b.x
	if not is_equal_approx(a.y, b.y):
		return a.y > b.y
	return a.z < b.z


## The lane position with the most enemies (and crates) ahead in the line of fire; nearer ones
## weigh more. Stays put when nothing is ahead.
static func densest_x(world: SimWorld) -> float:
	var half := world.lane_width * 0.5
	var ex := world.enemy_x
	var ez := world.enemy_z
	var cx := world.crates.x
	var cz := world.crates.z
	var best_x := world.squad_x
	var best := 0.0
	var x := -half + AIM_STEP * 0.5
	while x < half:
		var score := 0.0
		for i in ex.size():
			if ez[i] < 0.0 and absf(ex[i] - x) <= FIRE_BAND:
				score += 1.0 / (1.0 - ez[i] * 0.1)
		for i in cx.size():
			if cz[i] < 0.0 and cz[i] > -20.0 and absf(cx[i] - x) <= FIRE_BAND:
				score += 3.0
		if score > best:
			best = score
			best_x = x
		x += AIM_STEP
	return best_x


func _dps_ratio(unit: int) -> float:
	if unit < 0:
		return 1.0
	var basic := registry.units[registry.battle.squad_unit]
	var def := registry.units[unit]
	var basic_dps := basic.damage * basic.shots * basic.fire_rate
	return def.damage * def.shots * def.fire_rate / maxf(basic_dps, 1e-6)


## Whether half the army's fire, for the time the gate needs to arrive, breaks its seal.
func _can_break(world: SimWorld, i: int) -> bool:
	var speed := maxf(world.scroll_speed, 0.1)
	var seconds := -world.gate_z[i] / speed
	return world.gate_seal_hp[i] <= world.power * seconds * 0.5
