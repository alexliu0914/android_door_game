class_name GateValues
extends RefCounted
## Turns a gate's value v (the expected share of extra power, GAME_BALANCE.md 5.1) into the
## number the gate applies, and builds growth ladders. Pure functions of the gates.json numbers
## and a few army figures, so the rules are testable without a world.

## Slack for comparing floats that were rounded to a step like 0.05.
const EPSILON := 1e-6


## The army figures a conversion depends on, read from the state when a row is generated.
class Army:
	extends RefCounted
	## Base DPS of the soldiers on the field, without bonuses.
	var field_dps: float
	## Base DPS of one soldier of the squad's basic unit.
	var unit_dps: float
	## Field plus reserve; a multiply gate must add at least one of them.
	var total_soldiers: int
	var atk_bonus: float
	var spd_bonus: float
	var range_bonus: float

	func bonus(kind: GateEffect.Kind) -> float:
		match kind:
			GateEffect.Kind.ATK:
				return atk_bonus
			GateEffect.Kind.SPD:
				return spd_bonus
			GateEffect.Kind.RANGE:
				return range_bonus
		return 0.0


## Room left under the cap of a bonus effect; INF for effects without a cap.
static func remaining_cap(def: GatesDef, kind: GateEffect.Kind, army: Army) -> float:
	return def.effect_cap[kind] - army.bonus(kind)


## An effect may be drawn unless it is a bonus with less room left than one rounding step, or a
## multiply whose smallest useful factor is above plain_max.
static func is_available(def: GatesDef, kind: GateEffect.Kind, army: Army) -> bool:
	if kind == GateEffect.Kind.MULTIPLY:
		return min_multiply(def, army) <= def.multiply_plain_max + EPSILON
	return remaining_cap(def, kind, army) + EPSILON >= def.effect_round[kind]


## Smallest factor, in rounding steps, that adds at least one soldier once the total is floored.
## Without it a x1.2 gate on 3 soldiers does nothing.
static func min_multiply(def: GatesDef, army: Army) -> float:
	var step := def.effect_round[GateEffect.Kind.MULTIPLY]
	if army.total_soldiers <= 0:
		return INF
	var needed := float(army.total_soldiers + 1) / float(army.total_soldiers)
	return maxf(ceilf(needed / step - EPSILON) * step, 1.0 + step)


## Smallest step between two ladder levels and smallest magnitude of a positive gate.
static func unit_step(def: GatesDef, kind: GateEffect.Kind) -> float:
	return def.effect_round[kind]


## v to amount without minimums or caps: COUNT is a whole number of soldiers (negative for a
## negative v), MULTIPLY is 1 + v, ATK and SPD scale v by the bonus already held.
static func raw_amount(def: GatesDef, kind: GateEffect.Kind, v: float, army: Army) -> float:
	var step := def.effect_round[kind]
	match kind:
		GateEffect.Kind.COUNT:
			return float(roundi(v * _count_ratio(army)))
		GateEffect.Kind.MULTIPLY:
			return snappedf(1.0 + v, step)
		GateEffect.Kind.RANGE:
			return def.range_amount
		_:
			return snappedf(v * (1.0 + army.bonus(kind)), step)


## Soldiers per unit of v: the field's DPS in basic-unit soldiers. A basic unit without damage
## has no DPS to divide by, so head count stands in for it.
static func _count_ratio(army: Army) -> float:
	if army.unit_dps <= 0.0:
		return float(army.total_soldiers)
	return army.field_dps / army.unit_dps


## The amount of a plain (single level) gate: at least one rounding step of effect, at least one
## soldier, a negative COUNT at least -1, plain multiplies below plain_max, bonuses within the cap.
static func plain_amount(def: GatesDef, kind: GateEffect.Kind, v: float, army: Army) -> float:
	var amount := raw_amount(def, kind, v, army)
	var step := def.effect_round[kind]
	match kind:
		GateEffect.Kind.COUNT:
			return minf(amount, -1.0) if v < 0.0 else maxf(amount, 1.0)
		GateEffect.Kind.MULTIPLY:
			return clampf(maxf(amount, min_multiply(def, army)), 1.0 + step, def.multiply_plain_max)
		GateEffect.Kind.RANGE:
			return minf(amount, remaining_cap(def, kind, army))
		_:
			return clampf(amount, step, maxf(remaining_cap(def, kind, army), step))


## Whether the effect can have a growth ladder: RANGE has one fixed amount, so no.
static func can_grow(kind: GateEffect.Kind) -> bool:
	return kind != GateEffect.Kind.RANGE


## Fills a strictly increasing ladder of `steps` values from value v_start to v_full (linear in
## v), each converted like a plain gate except that a multiply is not held below plain_max and a
## COUNT may cross zero. Levels the rounding made equal are pushed up by one step. A bonus whose
## top would pass the cap is pulled down from the top instead; returns false (leaving `out`
## unspecified) when that leaves no room for `steps` distinct positive levels.
static func build_ladder(
	def: GatesDef,
	kind: GateEffect.Kind,
	v_start: float,
	v_full: float,
	army: Army,
	out: PackedFloat32Array
) -> bool:
	var steps := def.growth_steps
	var step := unit_step(def, kind)
	out.resize(steps)
	for k in steps:
		var v := lerpf(v_start, v_full, float(k) / float(maxi(steps - 1, 1)))
		out[k] = _ladder_level(def, kind, v, army)
		if k > 0:
			out[k] = maxf(out[k], snappedf(out[k - 1] + step, step))
	if def.effect_cap[kind] == INF:
		return true
	var top := snappedf(remaining_cap(def, kind, army), step)
	if top > remaining_cap(def, kind, army) + EPSILON:
		top -= step
	if out[steps - 1] > top + EPSILON:
		out[steps - 1] = top
		for k in range(steps - 2, -1, -1):
			out[k] = minf(out[k], snappedf(out[k + 1] - step, step))
	return out[0] + EPSILON >= step


static func _ladder_level(def: GatesDef, kind: GateEffect.Kind, v: float, army: Army) -> float:
	var amount := raw_amount(def, kind, v, army)
	var step := def.effect_round[kind]
	match kind:
		GateEffect.Kind.COUNT:
			if v > 0.0:
				return maxf(amount, 1.0)
			return minf(amount, -1.0) if v < 0.0 else 0.0
		GateEffect.Kind.MULTIPLY:
			return maxf(amount, 1.0 + step)
		_:
			return maxf(amount, step)
