class_name GateValues
extends RefCounted
## Gate numbers for the generator (D22, ARCHITECTURE.md 4.11): the room left under a bonus cap,
## the smallest multiplier that adds a soldier, and growth ladders between two values. Pure
## functions of the gates.json numbers and a few army figures, testable without a world.

## Slack for comparing floats that were rounded to a step like 0.05.
const EPSILON := 1e-6


## The army figures the generator reads from the state when it makes a row.
class Army:
	extends RefCounted
	## Field plus reserve.
	var total_soldiers: int
	## Field plus reserve per unit type. ArmyOps.multiply floors each type on its own, so the
	## smallest useful multiplier depends on them; empty means one type of total_soldiers.
	var type_totals := PackedInt32Array()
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


## Whether a bonus of this kind can still give at least one rounding step.
static func has_room(def: GatesDef, kind: GateEffect.Kind, army: Army) -> bool:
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


## A growth gate's value ladder: level k applies base + k x step, k = 0 .. levels - 1.
class Ladder:
	extends RefCounted
	var base: float
	var step: float
	var levels: int


## Fills `out` with the arithmetic ladder from start to end, one rounding unit of the effect per
## level; when that would take more than growth.max_levels levels, the step grows to a whole
## number of units and the top is the last level that fits under end. Returns false (leaving
## `out` unspecified) when fewer than two levels fit.
static func ladder_between(
	def: GatesDef, kind: GateEffect.Kind, start: float, end: float, out: Ladder
) -> bool:
	return _fill_ladder(def, def.effect_round[kind], start, end, out)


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
