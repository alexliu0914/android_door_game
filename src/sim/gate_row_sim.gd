class_name GateRowSim
extends RefCounted
## Gate row generator v2 (D23, ARCHITECTURE.md 4.11, GAME_BALANCE.md section 11): a row is a
## template from gates.json drawn by weight, its numbers scaled to the army's effective head
## count. LevelDirector decides when a row is due; every random draw goes through the GATE stream.

const GATE := SimRng.Stream.GATE
## Most gates a template may hold (gates.schema.json).
const MAX_GATES := 3


## Spawns waiting rows while a whole row fits; the rest wait for the next step.
static func flush(s: SimState) -> void:
	while s.pending_gate_rows > 0 and s.gates.count + MAX_GATES <= GateStore.CAPACITY:
		spawn_row(s)
		s.pending_gate_rows -= 1


static func army_figures(s: SimState) -> GateValues.Army:
	var army := GateValues.Army.new()
	army.total_soldiers = ArmyOps.total_soldiers(s)
	army.atk_bonus = s.atk_bonus
	army.spd_bonus = s.spd_bonus
	army.range_bonus = s.range_bonus
	return army


## The head count gate numbers scale with: the army, kept between scale.floor and scale.cap.
static func effective_head_count(s: SimState) -> int:
	var g := s.registry.gates
	return clampi(ArmyOps.total_soldiers(s), g.scale_floor, maxi(g.scale_cap, g.scale_floor))


static func spawn_row(s: SimState) -> void:
	var def := s.registry.gates
	var army := army_figures(s)
	var template := _draw_template(s, def, army)
	var specs := _fit(template.gates, reachable_gates(s))
	var n := specs.size()
	_shuffle(s, specs)
	var width := s.battle.lane_width / float(n)
	var n_eff := effective_head_count(s)
	var safe := row_safe_gain(s, specs, n_eff, army, false)
	var best := row_safe_gain(s, specs, n_eff, army, true)
	for i in n:
		var x0 := -s.half_lane() + width * i
		_place(s, specs[i], Vector2(x0, x0 + width), n_eff, army, n == 1, Vector2(safe, best))
	s.gate_rows_spawned += 1


## The soldiers the row's best plain gate gives now, as basic soldiers (P4-A1.5): a soldier gate
## its count, a multiplier its ArmyOps.multiply_gain, a unit gate its count x power_cost; NAN when
## no plain gate gives soldiers. Bonuses never count. A sealed gate pays only once broken, so it is
## left out of the safe comparison (the gold frame), but `with_sealed` counts it: a growth gate is
## priced against the best reward its row offers, or it could never beat the seal beside it.
static func row_safe_gain(
	s: SimState,
	specs: Array[GateTemplate.Spec],
	n_eff: int,
	army: GateValues.Army,
	with_sealed: bool
) -> float:
	var best := NAN
	for spec in specs:
		if spec.is_growth() or (spec.seal_seconds > 0.0 and not with_sealed):
			continue
		var v := _value(s, spec, spec.start, n_eff, army)
		var gain := comparable_gain(s, spec.kind, spec.unit, v, army.total_soldiers)
		if gain > 0.0 and (is_nan(best) or gain > best):
			best = gain
	return best


## Soldiers a gate of `kind` showing `value` gives an army of `total`, as basic soldiers: what the
## gold frame compares, at spawn (row_safe_gain) and live (GateGold, D30). A unit gate counts its
## units by power cost; NAN for bonuses.
static func comparable_gain(s: SimState, kind: int, unit: int, value: float, total: int) -> float:
	var gain := ArmyOps.soldier_gain(total, kind, value)
	if kind == GateEffect.Kind.UNIT:
		gain *= s.registry.units[unit].power_cost
	return gain


## One gate of the row. A lone gate cannot be dodged, so its ladder never starts below zero.
static func _place(
	s: SimState,
	spec: GateTemplate.Spec,
	span: Vector2,
	n_eff: int,
	army: GateValues.Army,
	alone: bool,
	safe: Vector2
) -> void:
	var def := s.registry.gates
	var kind := spec.kind as GateEffect.Kind
	var start := _value(s, spec, spec.start, n_eff, army)
	var row := s.gate_rows_spawned
	var z := s.battle.spawn_z
	var gate := -1
	if spec.is_growth():
		var top := NAN
		if spec.risk >= 0:
			# safe.x: the comparable safe gain (gold frame); safe.y: the best reward of the row.
			var base := safe.y
			if is_nan(base):
				base = roundf(def.growth_reference_safe * n_eff)
			var ends := risk_ends(def, spec, maxf(base, 1.0), army.total_soldiers)
			start = ends.x
			top = ends.y
		else:
			top = _value(s, spec, spec.top, n_eff, army)
		if alone:
			start = maxf(start, 0.0)
		var ladder := GateValues.Ladder.new()
		if GateValues.ladder_between(def, kind, start, top, ladder):
			var hp := level_hp(s, ladder.levels)
			gate = s.gates.add(
				row, kind, span.x, span.y, z, ladder.base, ladder.step, ladder.levels, hp
			)
			if spec.risk >= 0:
				s.gates.compare_gain[gate] = safe.x
	if gate < 0:
		gate = s.gates.add(row, kind, span.x, span.y, z, start)
	s.gates.unit[gate] = spec.unit
	if spec.seal_seconds > 0.0:
		s.gates.seal_hp[gate] = spec.seal_seconds * fire_power(s)
		s.gates.seal_max[gate] = s.gates.seal_hp[gate]


## Start and top of a risk gate against a comparable gain `base` (P4-A1.5): top = risk top x base;
## a soldier gate starts low enough to turn positive at positive_at of its climb, but never takes
## more than max_loss of the real head count (a divide gate keeps its ÷2 start).
static func risk_ends(def: GatesDef, spec: GateTemplate.Spec, base: float, total: int) -> Vector2:
	var top := maxf(1.0, roundf(def.risk_top[spec.risk] * base))
	if spec.kind != GateEffect.Kind.COUNT:
		return Vector2(spec.start, top)
	var p := def.risk_positive_at[spec.risk]
	var loss := roundf(top * p / (1.0 - p))
	var cap := maxf(1.0, floorf(def.growth_max_loss * total))
	return Vector2(-minf(loss, cap), top)


## A template number turned into what the gate shows: soldiers scale with the head count (unit
## gates by the unit's power cost), multipliers stay at least useful, bonuses stay within the cap.
static func _value(
	s: SimState, spec: GateTemplate.Spec, raw: float, n_eff: int, army: GateValues.Army
) -> float:
	var def := s.registry.gates
	var kind := spec.kind as GateEffect.Kind
	match kind:
		GateEffect.Kind.COUNT:
			var count := float(roundi(raw * n_eff))
			return count if count != 0.0 or raw == 0.0 else signf(raw)
		GateEffect.Kind.UNIT:
			var cost := s.registry.units[spec.unit].power_cost
			return maxf(1.0, roundf(raw * n_eff / cost))
		GateEffect.Kind.DIVIDE:
			# Below zero the value is the divisor code (-1 is ÷2); above it, soldiers.
			return raw if raw < 0.0 else float(roundi(raw * n_eff))
		GateEffect.Kind.MULTIPLY:
			if raw <= 1.0:
				return raw
			return maxf(raw, GateValues.min_multiply(def, army))
		_:
			var room := snappedf(GateValues.remaining_cap(def, kind, army), def.effect_round[kind])
			return minf(raw, room)


## The template's gates, at most `room` of them. When some must go, negative plain gates go
## first: the gates that stay are the choice, and a lone loss could not be dodged.
static func _fit(gates: Array[GateTemplate.Spec], room: int) -> Array[GateTemplate.Spec]:
	var kept: Array[GateTemplate.Spec] = gates.duplicate()
	var i := kept.size() - 1
	while kept.size() > room and i >= 0:
		if not kept[i].is_growth() and kept[i].start < 0.0:
			kept.remove_at(i)
		i -= 1
	kept.resize(mini(kept.size(), room))
	return kept


## Templates whose bonus gates still have room, drawn by weight.
static func _draw_template(s: SimState, def: GatesDef, army: GateValues.Army) -> GateTemplate:
	var total := 0.0
	for t in def.templates:
		total += t.weight if _usable(def, t, army) else 0.0
	var roll := s.rng.next_float(GATE) * total
	var last: GateTemplate = def.templates[0]
	for t in def.templates:
		if not _usable(def, t, army) or t.weight <= 0.0:
			continue
		last = t
		roll -= t.weight
		if roll < 0.0:
			return t
	return last


static func _usable(def: GatesDef, t: GateTemplate, army: GateValues.Army) -> bool:
	for spec in t.gates:
		var kind := spec.kind as GateEffect.Kind
		if def.effect_cap[kind] != INF and not GateValues.has_room(def, kind, army):
			return false
	return true


## Fisher-Yates on the GATE stream, so a template's gates do not always stand in the same order.
static func _shuffle(s: SimState, specs: Array) -> void:
	for i in range(specs.size() - 1, 0, -1):
		var j := s.rng.range_int(GATE, 0, i)
		var tmp: Variant = specs[i]
		specs[i] = specs[j]
		specs[j] = tmp


## Most gates a row may hold so the squad can still take each one. A gate is lane/n wide, and the
## outermost gate beats its neighbour only while the formation's half-width is under that width.
## The row arrives ~20 s after it spawns, so the width is that of the field grown by the largest
## plain multiply (the army may pass a gate before then).
static func reachable_gates(s: SimState) -> int:
	var b := s.battle
	var half_width := (b.columns_for(s.soldiers.count) - 1) * b.formation_spacing * 0.5
	if b.formation_shape == BattleDef.SHAPE_CIRCLE:
		half_width = b.circle_radius(s.soldiers.count)
	half_width += s.max_unit_radius
	var n := MAX_GATES
	while n > 1 and half_width >= b.lane_width / n:
		n -= 1
	return n


## The army's lasting fire power, never below scale.floor soldiers of the basic unit, so the first
## gates of a lone soldier are not free.
static func fire_power(s: SimState) -> float:
	var g := s.registry.gates
	var floor_power := g.scale_floor * s.unit_dps[s.battle.squad_unit]
	return maxf(ArmyOps.lasting_power(s), floor_power)


## Damage per level of a growth gate of `levels` levels (P4-A1.5, ARCHITECTURE.md 4.14): the
## level's expected fire power when the gate arrives, over the shooting window, times the expected
## hit rate and fill share. The player's own fire does not enter, so growing it keeps its worth.
static func level_hp(s: SimState, levels: int) -> float:
	return full_durability(s) / float(maxi(levels - 1, 1))


static func full_durability(s: SimState) -> float:
	var g := s.registry.gates
	var b := s.battle
	var travel := -b.spawn_z
	var window := 1.0
	var arrival := s.level_time
	if b.scroll_speed > 0.0:
		var basic_range: float = s.unit_range[b.squad_unit]
		window = minf(basic_range, travel) / b.scroll_speed
		arrival += travel / b.scroll_speed
	var power := s.level.growth_power(arrival)
	return power * window * g.growth_hit_rate * g.growth_fill_share * g.growth_durability_scale
