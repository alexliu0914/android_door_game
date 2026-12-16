class_name BotLane
extends RefCounted
## What a bot reads off the lane beyond gates (D23): the next barrel row and where to break
## through it, spike traps to stay clear of, and how far a growth gate can still be shot up.

## Barrel rows and spikes closer than this many metres ahead are dealt with.
const LOOKAHEAD := 18.0
## Clearance kept from a spike trap's edge.
const SPIKE_MARGIN := 0.2


## Squad x that gets through the nearest barrel row: the middle of an open gap wide enough for
## the formation, else the barrel the bot shoots its way through (chosen by `pick`, a Callable
## taking the row's barrel indices and returning one). NAN when no row is near, or when a gate row
## comes first.
static func through_barrels(world: SimWorld, pick: Callable) -> float:
	var row := nearest_barrel_row(world)
	if row.is_empty() or _gate_row_before(world, world.crates.z[row[0]]):
		return NAN
	var gap := widest_gap(world, row)
	if gap.y - gap.x >= Bot.extent(world) * 2.0:
		return (gap.x + gap.y) * 0.5
	return world.crates.x[pick.call(row)]


## Whether a gate row lies between the squad and a barrel row at barrel_z: deal with it first,
## or lining up for the barrel can carry the squad through that row's worse gate.
static func _gate_row_before(world: SimWorld, barrel_z: float) -> bool:
	for z in world.gate_z:
		if z > barrel_z and z < 0.5:
			return true
	return false


## Indices of the unbroken barrels of the nearest row ahead within LOOKAHEAD.
static func nearest_barrel_row(world: SimWorld) -> PackedInt32Array:
	var c := world.crates
	var zs := c.z
	var hp := c.hp
	var nearest := -INF
	for i in c.count:
		if hp[i] > 0.0 and zs[i] < 0.5 and zs[i] > -LOOKAHEAD:
			nearest = maxf(nearest, zs[i])
	var out := PackedInt32Array()
	if nearest == -INF:
		return out
	for i in c.count:
		if hp[i] > 0.0 and absf(zs[i] - nearest) < 0.3:
			out.append(i)
	return out


## The widest stretch of lane the row leaves open, as (from, to).
static func widest_gap(world: SimWorld, row: PackedInt32Array) -> Vector2:
	var half := world.lane_width * 0.5
	var spans := []
	for i in row:
		spans.append(
			Vector2(
				world.crates.x[i] - world.crates.half_width[i],
				world.crates.x[i] + world.crates.half_width[i]
			)
		)
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var best := Vector2.ZERO
	var edge := -half
	for span: Vector2 in spans:
		if span.x - edge > best.y - best.x:
			best = Vector2(edge, span.x)
		edge = maxf(edge, span.y)
	if half - edge > best.y - best.x:
		best = Vector2(edge, half)
	return best


## The barrel a skilled player shoots: the one that can break in time and pays most (a weapon,
## then soldiers, then a bomb that clears its neighbours), the weakest among equals.
static func best_barrel(world: SimWorld, row: PackedInt32Array) -> int:
	var best := row[0]
	var best_score := -INF
	for i in row:
		var score := _reward_score(world, i) - world.crates.hp[i] / maxf(world.power, 1.0)
		if score > best_score:
			best_score = score
			best = i
	return best


static func _reward_score(world: SimWorld, i: int) -> float:
	if world.crates.explosive[i] == 1:
		return 2.0
	match world.crates.reward[i]:
		CrateReward.Kind.WEAPON:
			return 4.0
		CrateReward.Kind.COUNT:
			return 3.0
		CrateReward.Kind.SPD, CrateReward.Kind.ATK:
			return 1.0
	return 0.0


## x moved off any spike trap ahead that the formation at x would touch.
static func clear_of_spikes(world: SimWorld, x: float) -> float:
	var h := world.hazards
	var half := Bot.extent(world) + SPIKE_MARGIN
	# Only centres the squad can reach (squeeze included); one past it is clamped back onto the trap.
	var limit := world.squad_reach
	var out := x
	for i in h.count:
		if h.z[i] < -LOOKAHEAD or h.z[i] > h.depth + 1.0:
			continue
		if out + half > h.x_min[i] and out - half < h.x_max[i]:
			var left := h.x_min[i] - half
			var right := h.x_max[i] + half
			var go_left := absf(out - left) <= absf(out - right) and left > -limit
			out = left if go_left or right > limit else right
	return out


## A growth gate's value once shot up as far as the army can before it arrives: about
## growth.fill_seconds of full fire fill it (longer for an army below scale.floor), and the gate is
## in range for its last metres.
static func reachable_value(world: SimWorld, registry: DataRegistry, i: int) -> float:
	var now := world.gate_value[i]
	if world.gate_levels[i] <= 1:
		return now
	var top := world.gate_top_value[i]
	var unit := registry.units[registry.battle.squad_unit]
	var reach := unit.attack_range * (1.0 + world.range_bonus)
	var seconds := minf(-world.gate_z[i], reach) / maxf(world.scroll_speed, 0.1)
	# The gate was priced for at least scale.floor soldiers' fire; a smaller army takes longer.
	var floor_power := registry.gates.scale_floor * unit.damage * unit.shots * unit.fire_rate
	var slower := maxf(floor_power, world.power) / maxf(world.power, 1.0)
	var needed := (1.0 - world.gate_progress[i]) * registry.gates.growth_fill_seconds * slower * 1.5
	if needed <= 0.0:
		return top
	return now + (top - now) * clampf(seconds / needed, 0.0, 1.0)
