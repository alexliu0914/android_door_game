class_name GateRowSim
extends RefCounted
## Step 1': gate row timer and generator v1 (ARCHITECTURE.md 4.9, GAME_BALANCE.md section 5).
## Every random draw goes through the GATE stream. Not run in STRESS mode.

const GATE := SimRng.Stream.GATE


static func run(s: SimState, input: SimInput) -> void:
	if s.config.mode != RunConfig.Mode.BATTLE:
		return
	s.gate_timer -= SimState.DT
	while s.gate_timer <= 0.0:
		s.pending_gate_rows += 1
		s.gate_timer += s.registry.gates.row_interval
	if input.spawn_gate_row:
		s.pending_gate_rows += 1
	flush(s)


## Spawns waiting rows while a whole row (up to max_gates) fits; the rest wait for the next step.
static func flush(s: SimState) -> void:
	var need := s.registry.gates.max_gates
	while s.pending_gate_rows > 0 and s.gates.count + need <= GateStore.CAPACITY:
		spawn_row(s)
		s.pending_gate_rows -= 1


## Budget of row `index`: base falling linearly to end over rows_to_end rows, then flat.
static func row_budget(def: GatesDef, index: int) -> float:
	var t := minf(float(index) / float(maxi(def.rows_to_end, 1)), 1.0)
	return lerpf(def.budget_base, def.budget_end, t)


static func army_figures(s: SimState) -> GateValues.Army:
	var army := GateValues.Army.new()
	army.field_dps = ArmyOps.base_dps(s)
	army.unit_dps = s.unit_dps[s.battle.squad_unit]
	army.total_soldiers = ArmyOps.total_soldiers(s)
	army.atk_bonus = s.atk_bonus
	army.spd_bonus = s.spd_bonus
	army.range_bonus = s.range_bonus
	return army


static func spawn_row(s: SimState) -> void:
	var def := s.registry.gates
	var budget := row_budget(def, s.gate_rows_spawned)
	var army := army_figures(s)
	# A row never holds more gates than there are distinct effects left to draw (capped bonuses
	# drop out), so no effect repeats. The draw comes first so the random sequence is unchanged.
	var n := mini(s.rng.range_int(GATE, def.min_gates, def.max_gates), _drawable_count(def, army))
	n = mini(n, reachable_gates(s))
	var negative := -1
	# A negative gate needs a non-negative neighbour to dodge to; a lone gate is never negative.
	if s.rng.next_float(GATE) < def.negative_chance and n >= 2:
		negative = s.rng.range_int(GATE, 0, n - 1)
	var kinds := _draw_effects(s, def, army, n, negative)
	var best := _draw_best(s, n, negative)
	var amounts := PackedFloat32Array()
	amounts.resize(n)
	for i in n:
		var v := _gate_v(s, def, budget, i, best, negative)
		amounts[i] = GateValues.plain_amount(def, kinds[i] as GateEffect.Kind, v, army)
	var grown := _try_growth(s, def, budget, army, kinds, negative)
	var width := s.battle.lane_width / float(n)
	for i in n:
		var x0 := -s.half_lane() + width * i
		if i == grown.index:
			var l := grown.ladder
			s.gates.add(
				s.gate_rows_spawned,
				kinds[i],
				x0,
				x0 + width,
				s.battle.spawn_z,
				l.base,
				l.step,
				l.levels,
				level_hp(s)
			)
		else:
			s.gates.add(s.gate_rows_spawned, kinds[i], x0, x0 + width, s.battle.spawn_z, amounts[i])
	s.gate_rows_spawned += 1


## Damage a growth gate made now needs per level: the base damage of one ordinary soldier's
## bullet, more for a stronger army so that a big army does not max a gate in an instant
## (GAME_BALANCE.md 5.3). P3's hp_scale(p) multiplies in later.
static func level_hp(s: SimState) -> float:
	var g := s.registry.gates
	return g.growth_hp_per_level * maxf(1.0, ArmyOps.power(s) / g.growth_reference_power)


## Effects of the row's gates: distinct, drawn by weight among those still available. A negative
## gate is always a COUNT gate.
static func _draw_effects(
	s: SimState, def: GatesDef, army: GateValues.Army, n: int, negative: int
) -> PackedInt32Array:
	var kinds := PackedInt32Array()
	kinds.resize(n)
	var taken := PackedInt32Array()
	if negative >= 0:
		kinds[negative] = GateEffect.Kind.COUNT
		taken.append(GateEffect.Kind.COUNT)
	for i in n:
		if i == negative:
			continue
		var kind := _draw_kind(s, def, army, taken)
		kinds[i] = kind
		taken.append(kind)
	return kinds


static func _draw_kind(
	s: SimState, def: GatesDef, army: GateValues.Army, taken: PackedInt32Array
) -> int:
	var total := 0.0
	for kind in GateEffect.KIND_COUNT:
		if _can_draw(def, army, taken, kind):
			total += def.effect_weight[kind]
	var roll := s.rng.next_float(GATE) * total
	var last := 0
	for kind in GateEffect.KIND_COUNT:
		if not _can_draw(def, army, taken, kind):
			continue
		last = kind
		roll -= def.effect_weight[kind]
		if roll < 0.0:
			return kind
	return last


## Most gates a row may hold so the squad can still take each one. A gate is lane/n wide, and the
## outermost gate beats its neighbour only while the formation's half-width is under that width.
## The row arrives ~20 s after it spawns, so the width is that of the field grown by the largest
## plain multiply (the army may pass a gate before then).
static func reachable_gates(s: SimState) -> int:
	var b := s.battle
	var grown := mini(
		ceili(s.soldiers.count * s.registry.gates.multiply_plain_max), SoldierStore.CAPACITY
	)
	var half_width := (b.columns_for(grown) - 1) * b.formation_spacing * 0.5 + s.max_unit_radius
	var n := s.registry.gates.max_gates
	while n > 1 and half_width >= b.lane_width / n:
		n -= 1
	return n


static func _drawable_count(def: GatesDef, army: GateValues.Army) -> int:
	var none := PackedInt32Array()
	var count := 0
	for kind in GateEffect.KIND_COUNT:
		if _can_draw(def, army, none, kind):
			count += 1
	return count


static func _can_draw(
	def: GatesDef, army: GateValues.Army, taken: PackedInt32Array, kind: int
) -> bool:
	if taken.has(kind) or def.effect_weight[kind] <= 0.0:
		return false
	return GateValues.is_available(def, kind as GateEffect.Kind, army)


## Index of the row's best gate, never the negative one.
static func _draw_best(s: SimState, n: int, negative: int) -> int:
	if negative < 0:
		return s.rng.range_int(GATE, 0, n - 1)
	var pick := s.rng.range_int(GATE, 0, n - 2)
	return pick if pick < negative else pick + 1


static func _gate_v(
	s: SimState, def: GatesDef, budget: float, i: int, best: int, negative: int
) -> float:
	if i == negative:
		return budget * def.negative_value
	if negative >= 0 and absi(i - negative) == 1:
		return budget * def.negative_neighbor
	if i == best:
		return budget * s.rng.range_float(GATE, def.best_min, def.best_max)
	return budget * s.rng.range_float(GATE, def.other_min, def.other_max)


## With growth.chance one non-negative gate that can grow becomes a growth gate. Returns its
## index (-1 for none) and ladder.
static func _try_growth(
	s: SimState,
	def: GatesDef,
	budget: float,
	army: GateValues.Army,
	kinds: PackedInt32Array,
	negative: int
) -> GrowthPick:
	var pick := GrowthPick.new()
	if s.rng.next_float(GATE) >= def.growth_chance:
		return pick
	var candidates := PackedInt32Array()
	for i in kinds.size():
		# A negative gate and its raised neighbours keep their values: a ladder starts low and
		# would undo the raise that pays for standing next to the negative gate.
		if negative >= 0 and absi(i - negative) <= 1:
			continue
		if GateValues.can_grow(kinds[i] as GateEffect.Kind):
			candidates.append(i)
	if candidates.is_empty():
		return pick
	var index := candidates[s.rng.range_int(GATE, 0, candidates.size() - 1)]
	var kind := kinds[index] as GateEffect.Kind
	var v_start := budget * def.growth_start_ratio
	if kind == GateEffect.Kind.COUNT:
		# A lone gate cannot be avoided, so it never starts negative. The roll is drawn either way
		# so the random sequence does not depend on the row size.
		var negative_start := s.rng.next_float(GATE) < def.growth_negative_start_chance
		if negative_start and kinds.size() >= 2:
			v_start = budget * def.negative_value
	var ladder := GateValues.Ladder.new()
	if GateValues.build_ladder(def, kind, v_start, budget * def.growth_full_ratio, army, ladder):
		pick.index = index
		pick.ladder = ladder
	return pick


class GrowthPick:
	extends RefCounted
	var index: int = -1
	var ladder: GateValues.Ladder
