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
	## Field plus reserve per unit type. ArmyOps.multiply floors each type on its own, so the
	## smallest useful multiplier depends on them; empty means one type of total_soldiers.
	var type_totals := PackedInt32Array()
	var atk_bonus: float
	var spd_bonus: float
	var range_bonus: float
	## Base DPS of one soldier of the unit a UNIT gate adds (set per gate by the generator).
	var gate_unit_dps: float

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


## An effect may be drawn unless it is a bonus with less room left than one rounding step, a
## multiply whose smallest useful factor is above plain_max, or a unit gate with no unit to add.
static func is_available(def: GatesDef, kind: GateEffect.Kind, army: Army) -> bool:
	if kind == GateEffect.Kind.MULTIPLY:
		return min_multiply(def, army) <= def.multiply_plain_max + EPSILON
	if kind == GateEffect.Kind.UNIT:
		return not def.unit_gate_types.is_empty()
	if kind == GateEffect.Kind.DIVIDE:
		return false
	return remaining_cap(def, kind, army) + EPSILON >= def.effect_round[kind]


## Smallest factor, in rounding steps, that adds at least one soldier once each unit type's
## total is floored, as ArmyOps.multiply does. Without it a x1.2 gate on 3 soldiers does nothing,
## and neither does x1.2 on 3 riflemen and 3 shotgunners (3.6 floors to 3 for both).
static func min_multiply(def: GatesDef, army: Army) -> float:
	var step := def.effect_round[GateEffect.Kind.MULTIPLY]
	var totals := army.type_totals
	if totals.is_empty():
		totals = PackedInt32Array([army.total_soldiers])
	var largest := 0
	for n in totals:
		largest = maxi(largest, n)
	if largest <= 0:
		return INF
	# The largest group alone gains a soldier at (largest + 1) / largest, so the search ends there.
	var limit := ceilf(float(largest + 1) / float(largest) / step - EPSILON) * step
	var m := 1.0 + step
	while m < limit - EPSILON and _multiply_gain(totals, m) < 1:
		m += step
	return snappedf(m, step)


## Soldiers ArmyOps.multiply would add with factor m.
static func _multiply_gain(totals: PackedInt32Array, m: float) -> int:
	var gain := 0
	for n in totals:
		gain += floori(n * m + ArmyOps.MULTIPLY_EPSILON) - n
	return gain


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
		GateEffect.Kind.UNIT:
			return float(roundi(v * _unit_ratio(army)))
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


## Soldiers of the gate's unit per unit of v: the field's DPS in that unit's soldiers.
static func _unit_ratio(army: Army) -> float:
	if army.gate_unit_dps <= 0.0:
		return float(army.total_soldiers)
	return army.field_dps / army.gate_unit_dps


## The amount of a plain (single level) gate: at least one rounding step of effect, at least one
## soldier, a negative COUNT at least -1, plain multiplies below plain_max, bonuses within the cap.
static func plain_amount(def: GatesDef, kind: GateEffect.Kind, v: float, army: Army) -> float:
	var amount := raw_amount(def, kind, v, army)
	var step := def.effect_round[kind]
	match kind:
		GateEffect.Kind.COUNT:
			return minf(amount, -1.0) if v < 0.0 else maxf(amount, 1.0)
		GateEffect.Kind.UNIT:
			return maxf(amount, 1.0)
		GateEffect.Kind.MULTIPLY:
			return clampf(maxf(amount, min_multiply(def, army)), 1.0 + step, def.multiply_plain_max)
		GateEffect.Kind.RANGE:
			return minf(amount, remaining_cap(def, kind, army))
		_:
			return clampf(amount, step, maxf(remaining_cap(def, kind, army), step))


## Whether the effect can have a growth ladder: RANGE has one fixed amount, so no. A DIVIDE
## ladder is only made from a COUNT gate (build_divide_ladder).
static func can_grow(kind: GateEffect.Kind) -> bool:
	return kind != GateEffect.Kind.RANGE and kind != GateEffect.Kind.DIVIDE


## A growth gate's value ladder (D20): level k applies base + k x step, k = 0 .. levels - 1.
class Ladder:
	extends RefCounted
	var base: float
	var step: float
	var levels: int


## Fills `out` with the arithmetic ladder from value v_start to v_full (linear in v), each end
## converted like a plain gate except that a multiply is not held below plain_max and a COUNT may
## cross zero. The ladder climbs one rounding unit per level; when that would take more than
## growth.max_levels levels, the step grows to (end - start) / (max_levels - 1) rounded up to a
## whole number of rounding units, and the top is the last level that fits under the end. A
## bonus's end is capped by the room left. Returns false (leaving `out` unspecified) when fewer
## than two distinct levels fit; the gate then stays plain.
static func build_ladder(
	def: GatesDef, kind: GateEffect.Kind, v_start: float, v_full: float, army: Army, out: Ladder
) -> bool:
	var unit := unit_step(def, kind)
	var start := _ladder_level(def, kind, v_start, army)
	var end := maxf(_ladder_level(def, kind, v_full, army), start)
	if def.effect_cap[kind] != INF:
		var top := snappedf(remaining_cap(def, kind, army), unit)
		if top > remaining_cap(def, kind, army) + EPSILON:
			top -= unit
		end = minf(end, top)
	return _fill_ladder(def, unit, start, end, out)


## A divide growth gate (P3-10): from ÷divisor (value 1 - divisor) up to the COUNT top of v_full,
## one soldier per level, so it reads ÷2, +0, +1, ... as it is shot up.
static func build_divide_ladder(
	def: GatesDef, divisor: int, v_full: float, army: Army, out: Ladder
) -> bool:
	var end := maxf(_ladder_level(def, GateEffect.Kind.COUNT, v_full, army), 1.0)
	return _fill_ladder(def, 1.0, float(1 - divisor), end, out)


static func _fill_ladder(def: GatesDef, unit: float, start: float, end: float, out: Ladder) -> bool:
	var span := end - start
	if span + EPSILON < unit:
		return false
	var step := unit
	if span / unit + 1.0 > float(def.growth_max_levels) + EPSILON:
		step = ceilf(span / float(def.growth_max_levels - 1) / unit - EPSILON) * unit
	out.base = start
	out.step = step
	out.levels = floori(span / step + EPSILON) + 1
	return true


static func _ladder_level(def: GatesDef, kind: GateEffect.Kind, v: float, army: Army) -> float:
	var amount := raw_amount(def, kind, v, army)
	var step := def.effect_round[kind]
	match kind:
		GateEffect.Kind.COUNT:
			if v > 0.0:
				return maxf(amount, 1.0)
			return minf(amount, -1.0) if v < 0.0 else 0.0
		GateEffect.Kind.UNIT:
			return maxf(amount, 1.0)
		GateEffect.Kind.MULTIPLY:
			return maxf(amount, 1.0 + step)
		_:
			return maxf(amount, step)
