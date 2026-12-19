class_name ArmyOps
extends RefCounted
## Every change to the size, make-up and bonuses of the army goes through here (ARCHITECTURE.md
## 4.9): gates, deaths and the start of a run use the same few rules.

## Added to products so 10 x 1.1 does not floor to 10 because the float came out as 10.9999.
const MULTIPLY_EPSILON := 1e-6


static func reserve_total(s: SimState) -> int:
	var total := 0
	for n in s.reserve_by_type:
		total += n
	return total


## Field plus reserve.
static func total_soldiers(s: SimState) -> int:
	return s.soldiers.count + reserve_total(s)


## Soldiers on the field fill first; what does not fit waits in the reserve. New soldiers
## appear on their formation slot.
static func add_soldiers(s: SimState, type: int, n: int) -> void:
	if n <= 0:
		return
	var placed := mini(n, SoldierStore.CAPACITY - s.soldiers.count)
	var first_new := s.soldiers.count
	var hp := s.registry.units[type].hp
	for i in placed:
		s.soldiers.add(type, s.squad_x, 0.0, 0.0, 0.0, hp)
	s.reserve_by_type[type] += n - placed
	if placed > 0:
		s.events.push(SimEventBuffer.Kind.SOLDIERS_ADDED, s.squad_x, 0.0, float(placed), type)
		Formation.relayout(s, first_new)
		# Where each newcomer stands, so the view need not guess them from store order (a death
		# later in the frame swap-removes them before the events are read).
		for i in range(first_new, s.soldiers.count):
			s.events.push(
				SimEventBuffer.Kind.SOLDIER_LANDED,
				s.soldiers.pos_x[i],
				s.soldiers.pos_z[i],
				float(s.soldiers.ident[i]),
				type
			)


## The reserve pays first (type order), then the rearmost soldiers of the formation, so a
## negative gate takes head count and not firepower from the front.
static func remove_soldiers(s: SimState, n: int) -> void:
	var left := mini(n, total_soldiers(s))
	for type in s.reserve_by_type.size():
		var taken := mini(left, s.reserve_by_type[type])
		s.reserve_by_type[type] -= taken
		left -= taken
	if left <= 0:
		return
	var so := s.soldiers
	var rearmost := range(so.count)
	rearmost.sort_custom(
		func(a: int, b: int) -> bool:
			if so.slot_z[a] != so.slot_z[b]:
				return so.slot_z[a] > so.slot_z[b]
			return a > b
	)
	var doomed := rearmost.slice(0, left)
	doomed.sort()
	doomed.reverse()
	# Descending, so a swap-remove never moves a soldier that is still to be removed.
	for i: int in doomed:
		so.remove(i)
	s.formation_dirty = true


## The head count (field plus reserve) becomes ceil(total / divisor), never below one soldier;
## the difference leaves like any loss, reserve first (remove_soldiers).
static func divide(s: SimState, divisor: int) -> void:
	var total := total_soldiers(s)
	var keep := maxi(1, ceili(float(total) / float(maxi(divisor, 1))))
	if total > keep:
		remove_soldiers(s, total - keep)


## The army gains multiply_gain soldiers (P4-A1.5: at most a full field's worth of growth, so the
## reserve no longer compounds), shared between the unit types by their totals (field plus
## reserve): whole shares first, the rest one each by the largest fraction, ties to the lower type.
## They join through add_soldiers. A factor of 1 or below changes nothing.
static func multiply(s: SimState, m: float) -> void:
	var totals := reserve_by_type_totals(s)
	var total := 0
	for n in totals:
		total += n
	var gain := multiply_gain(total, m)
	if gain <= 0:
		return
	var shares := PackedInt32Array()
	var fractions := PackedFloat64Array()
	var given := 0
	for type in totals.size():
		var exact := float(gain) * totals[type] / total
		shares.append(floori(exact + MULTIPLY_EPSILON))
		fractions.append(exact - shares[type])
		given += shares[type]
	for k in gain - given:
		var best := 0
		for type in totals.size():
			if fractions[type] > fractions[best] + MULTIPLY_EPSILON:
				best = type
		shares[best] += 1
		fractions[best] = -1.0
	for type in totals.size():
		add_soldiers(s, type, shares[type])


## Soldiers a multiplier m gives an army of `total` (field plus reserve): (m - 1) times the head
## count, but counting at most a full field (SoldierStore.CAPACITY), so a big reserve does not
## multiply without end (P4-A1.5). Nothing for m <= 1; dividing is ArmyOps.divide's.
static func multiply_gain(total: int, m: float) -> int:
	if m <= 1.0:
		return 0
	return floori(mini(total, SoldierStore.CAPACITY) * (m - 1.0) + MULTIPLY_EPSILON)


## Soldiers a gate of `kind` showing `value` gives an army of `total` now, what its label must
## promise (P4-A1.5); NAN for bonuses, which give no soldiers. A unit gate counts its own units.
static func soldier_gain(total: int, kind: int, value: float) -> float:
	match kind:
		GateEffect.Kind.COUNT, GateEffect.Kind.UNIT:
			return roundf(value)
		GateEffect.Kind.MULTIPLY:
			return multiply_gain(total, value)
		GateEffect.Kind.DIVIDE:
			if value < 0.0:
				var keep := maxi(1, ceili(float(total) / float(1 - roundi(value))))
				return -float(total - mini(keep, total))
			return roundf(value)
	return NAN


## Additive team bonus (ATK, SPD or RANGE), kept between 0 and the cap in gates.json.
static func add_bonus(s: SimState, kind: GateEffect.Kind, amount: float) -> void:
	var cap := s.registry.gates.bonus_cap(kind)
	match kind:
		GateEffect.Kind.ATK:
			s.atk_bonus = clampf(s.atk_bonus + amount, 0.0, cap)
		GateEffect.Kind.SPD:
			s.spd_bonus = clampf(s.spd_bonus + amount, 0.0, cap)
		GateEffect.Kind.RANGE:
			s.range_bonus = clampf(s.range_bonus + amount, 0.0, cap)
		_:
			push_error("add_bonus: %s is not a bonus" % GateEffect.Kind.keys()[kind])


## Field plus reserve for each unit type.
static func reserve_by_type_totals(s: SimState) -> PackedInt32Array:
	var totals := s.reserve_by_type.duplicate()
	for i in s.soldiers.count:
		totals[s.soldiers.type_id[i]] += 1
	return totals


## Damage per second of the soldiers on the field before any team bonus.
static func base_dps(s: SimState) -> float:
	var dps := 0.0
	for i in s.soldiers.count:
		dps += s.unit_dps[s.soldiers.type_id[i]]
	return dps


## HUD power (GAME_BALANCE.md section 2): field soldiers only, crate boosts included.
static func power(s: SimState) -> float:
	return base_dps(s) * atk_factor(s) * spd_factor(s)


## Power from gate bonuses only, without crate boosts: what lasting figures such as a growth
## gate's cost are based on, since a boost ends long before the gate arrives.
static func lasting_power(s: SimState) -> float:
	var tier := s.weapon_tier
	var weapon := s.battle.weapon_damage[tier] * s.battle.weapon_rate[tier]
	return base_dps(s) * (1.0 + s.atk_bonus) * (1.0 + s.spd_bonus) * weapon


## Damage multiplier of every bullet: weapon tier times gate bonus plus crate boost.
static func atk_factor(s: SimState) -> float:
	return s.battle.weapon_damage[s.weapon_tier] * (1.0 + s.atk_bonus + s.buff_atk)


## Fire-rate multiplier: weapon tier times gate bonus plus crate boost.
static func spd_factor(s: SimState) -> float:
	return s.battle.weapon_rate[s.weapon_tier] * (1.0 + s.spd_bonus + s.buff_spd)


## Debug (P4-A5, SimInput.army_field): the army becomes exactly `field` squad units on the field
## (at most a full one) and `reserve` waiting, for the boss-fight test situations. The refill and
## the reinforcement start afresh, so one fight can show several situations.
static func debug_set(s: SimState, field: int, reserve: int) -> void:
	while s.soldiers.count > 0:
		s.soldiers.remove(s.soldiers.count - 1)
	s.reserve_by_type.fill(0)
	var on_field := mini(field, SoldierStore.CAPACITY)
	add_soldiers(s, s.battle.squad_unit, on_field)
	s.reserve_by_type[s.battle.squad_unit] += reserve
	s.formation_dirty = true
	s.boss_refill_wait = 0
	s.boss_refill_credit = 0.0
	s.boss_rescue_used = false
	s.boss_rescue_size = 0
	s.boss_refill_stopped = false


## The type that fills a field slot freed by a dead soldier of dead_type, taken out of the
## reserve: the same type, else the squad's basic unit, else any other type; -1 if the reserve
## is empty.
static func take_refill(s: SimState, dead_type: int) -> int:
	for type in [dead_type, s.battle.squad_unit]:
		if s.reserve_by_type[type] > 0:
			s.reserve_by_type[type] -= 1
			return type
	for type in s.reserve_by_type.size():
		if s.reserve_by_type[type] > 0:
			s.reserve_by_type[type] -= 1
			return type
	return -1
