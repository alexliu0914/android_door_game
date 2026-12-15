class_name CrateSim
extends RefCounted
## Step 7': supply crates (P3-9, ARCHITECTURE.md 4.10). Places crates the schedule released, moves
## them with the scroll, removes broken ones and those past despawn_z, and runs the short boosts
## down. damage() is the crates' side of ProjectileSim; give_buff() is shared with tests.

const GATE := SimRng.Stream.GATE


static func run(s: SimState) -> void:
	var c := s.crates
	var dz := s.scroll_speed * SimState.DT
	var i := c.count - 1
	# Backwards, so a swap-remove never moves a crate that is still to be checked.
	while i >= 0:
		c.prev_z[i] = c.z[i]
		c.z[i] += dz
		if c.hp[i] <= 0.0 or c.z[i] > s.battle.despawn_z:
			c.remove(i)
		i -= 1
	_tick_buffs(s)


## Puts released crates on the lane while there is room; the rest wait.
static func flush(s: SimState) -> void:
	while s.pending_crates > 0 and s.crates.count < CrateStore.CAPACITY:
		_spawn(s)
		s.pending_crates -= 1


## A crate takes bullet damage; at 0 hp it pays its reward at once (it is removed in run()).
static func damage(s: SimState, i: int, amount: float, x: float, z: float) -> void:
	var c := s.crates
	c.hp[i] -= amount
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)
	if c.hp[i] > 0.0:
		return
	c.hp[i] = 0.0
	var kind := c.reward[i]
	if kind == CrateReward.Kind.COUNT:
		ArmyOps.add_soldiers(s, s.battle.squad_unit, roundi(c.amount[i]))
	else:
		give_buff(s, kind, c.amount[i], s.registry.gates.crate_buff_seconds)
	s.events.push(SimEventBuffer.Kind.CRATE_BROKEN, c.x[i], c.z[i], c.amount[i], kind)


## A boost of the same kind keeps the larger amount and starts its time again; they never stack.
static func give_buff(s: SimState, kind: int, amount: float, seconds: float) -> void:
	match kind:
		CrateReward.Kind.SPD:
			s.buff_spd = maxf(s.buff_spd, amount)
			s.buff_spd_left = seconds
		CrateReward.Kind.ATK:
			s.buff_atk = maxf(s.buff_atk, amount)
			s.buff_atk_left = seconds


static func _tick_buffs(s: SimState) -> void:
	s.buff_spd_left = maxf(s.buff_spd_left - SimState.DT, 0.0)
	if s.buff_spd_left <= 0.0:
		s.buff_spd = 0.0
	s.buff_atk_left = maxf(s.buff_atk_left - SimState.DT, 0.0)
	if s.buff_atk_left <= 0.0:
		s.buff_atk = 0.0


static func _spawn(s: SimState) -> void:
	var def := s.registry.gates
	var limit := s.half_lane() - def.crate_width * 0.5
	var x := s.rng.range_float(GATE, -limit, limit)
	var kind := _draw_reward(s, def)
	var amount := def.crate_buff_amount
	if kind == CrateReward.Kind.COUNT:
		var v := GateRowSim.row_budget(def, s.progress()) * def.crate_count_ratio
		var army := GateRowSim.army_figures(s)
		amount = GateValues.plain_amount(def, GateEffect.Kind.COUNT, v, army)
	var hp := def.crate_hp_seconds * s.level.expected_power(s.progress())
	s.crates.add(x, s.battle.spawn_z, hp, kind, amount)


static func _draw_reward(s: SimState, def: GatesDef) -> int:
	var total := 0.0
	for w in def.crate_weight:
		total += w
	var roll := s.rng.next_float(GATE) * total
	var last := 0
	for kind in CrateReward.KIND_COUNT:
		if def.crate_weight[kind] <= 0.0:
			continue
		last = kind
		roll -= def.crate_weight[kind]
		if roll < 0.0:
			return kind
	return last
