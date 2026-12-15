class_name GateSeal
extends RefCounted
## Sealed gates for the generator (P3-8, ARCHITECTURE.md 4.10): one soldier gate of a row that
## did not get a growth gate is sealed. It is worth seal.value_ratio x the budget and has
## seal.hp_seconds of the expected power's fire in hit points.

const GATE := SimRng.Stream.GATE


static func seal(
	s: SimState,
	def: GatesDef,
	budget: float,
	army: GateValues.Army,
	plan: GateRowSim.RowPlan,
	negative: int
) -> void:
	var candidates := PackedInt32Array()
	for i in plan.kinds.size():
		# Like a growth gate, a seal leaves the negative gate and its raised neighbours alone.
		if negative >= 0 and absi(i - negative) <= 1:
			continue
		if plan.kinds[i] == GateEffect.Kind.COUNT or plan.kinds[i] == GateEffect.Kind.MULTIPLY:
			candidates.append(i)
	if candidates.is_empty():
		return
	var index := candidates[s.rng.range_int(GATE, 0, candidates.size() - 1)]
	var v := budget * def.seal_value_ratio
	plan.amounts[index] = sealed_amount(def, plan.kinds[index] as GateEffect.Kind, v, army)
	plan.seal_index = index
	plan.seal_hp = def.seal_hp_seconds * s.level.expected_power(s.progress())


## Like a plain gate, but a multiplier may pass plain_max: the seal is what pays for it.
static func sealed_amount(
	def: GatesDef, kind: GateEffect.Kind, v: float, army: GateValues.Army
) -> float:
	if kind == GateEffect.Kind.MULTIPLY:
		var amount := GateValues.raw_amount(def, kind, v, army)
		return maxf(amount, GateValues.min_multiply(def, army))
	return GateValues.plain_amount(def, kind, v, army)
