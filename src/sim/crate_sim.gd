class_name CrateSim
extends RefCounted
## Step 7': barrels (P3-9, P3-13, D23, ARCHITECTURE.md 4.11). Places the barrel rows the schedule
## released, moves them with the scroll, knocks out soldiers that run into an unbroken barrel,
## removes broken barrels and those past despawn_z, and runs the short boosts down. damage() is the
## barrels' side of ProjectileSim; give_buff() and raise_weapon() are shared with tests.

const GATE := SimRng.Stream.GATE


static func run(s: SimState) -> void:
	var c := s.crates
	var dz := s.scroll_speed * SimState.DT
	for i in c.count:
		c.prev_z[i] = c.z[i]
		c.z[i] += dz
	if not s.invincible:
		_crush(s)
	var i := c.count - 1
	# Backwards, so a swap-remove never moves a barrel that is still to be checked.
	while i >= 0:
		if c.hp[i] <= 0.0 or c.z[i] > s.battle.despawn_z:
			c.remove(i)
		i -= 1
	_tick_buffs(s)


## Puts released barrel rows on the lane while a whole row fits; the rest wait.
static func flush(s: SimState) -> void:
	while (
		s.pending_crates > 0
		and s.crates.count + s.registry.obstacles.row_max <= CrateStore.CAPACITY
	):
		_spawn_row(s)
		s.pending_crates -= 1
		s.barrel_lead = 0.0


## A barrel takes bullet damage; at 0 hp it pays its reward at once (it is removed in run()).
static func damage(s: SimState, i: int, amount: float, x: float, z: float) -> void:
	var c := s.crates
	c.hp[i] -= amount
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)
	if c.hp[i] > 0.0:
		return
	c.hp[i] = 0.0
	var kind := c.reward[i]
	match kind:
		CrateReward.Kind.COUNT:
			ArmyOps.add_soldiers(s, s.battle.squad_unit, roundi(c.amount[i]))
		CrateReward.Kind.WEAPON:
			raise_weapon(s)
		CrateReward.Kind.SPD, CrateReward.Kind.ATK:
			give_buff(s, kind, c.amount[i], s.registry.obstacles.buff_seconds)
	s.events.push(SimEventBuffer.Kind.CRATE_BROKEN, c.x[i], c.z[i], c.amount[i], kind)
	if c.explosive[i] == 1:
		_explode(s, c.x[i], c.z[i])


## A blast (P3-17): every unbroken barrel and living enemy within the radius takes damage_ratio x a
## barrel's base hit points. A barrel it breaks pays out (and blows, if explosive) in turn; each
## barrel breaks once, so the chain ends.
static func _explode(s: SimState, x: float, z: float) -> void:
	var o := s.registry.obstacles
	var r2 := o.explosion_radius * o.explosion_radius
	var blast := o.explosion_damage_ratio * o.hp_base * s.hp_scale()
	s.events.push(SimEventBuffer.Kind.EXPLOSION, x, z, o.explosion_radius, 0)
	var c := s.crates
	for j in c.count:
		if c.hp[j] > 0.0 and Vector2(c.x[j] - x, c.z[j] - z).length_squared() <= r2:
			damage(s, j, blast, c.x[j], c.z[j])
	var e := s.enemies
	for j in e.count:
		if e.hp[j] > 0.0 and Vector2(e.pos_x[j] - x, e.pos_z[j] - z).length_squared() <= r2:
			e.hp[j] -= blast
			e.last_hit_step[j] = s.step_index
			s.events.push(
				SimEventBuffer.Kind.ENEMY_HIT, e.pos_x[j], e.pos_z[j], blast, e.type_id[j]
			)


## One weapon tier up, never past the last.
static func raise_weapon(s: SimState) -> void:
	s.weapon_tier = mini(s.weapon_tier + 1, s.battle.weapon_look.size() - 1)


## A boost of the same kind keeps the larger amount and starts its time again; they never stack.
static func give_buff(s: SimState, kind: int, amount: float, seconds: float) -> void:
	match kind:
		CrateReward.Kind.SPD:
			s.buff_spd = maxf(s.buff_spd, amount)
			s.buff_spd_left = seconds
		CrateReward.Kind.ATK:
			s.buff_atk = maxf(s.buff_atk, amount)
			s.buff_atk_left = seconds


## Soldiers touching an unbroken barrel fall, one per place (SoldierStore.touch_trap); CleanupSim
## removes and refills them as for any death.
static func _crush(s: SimState) -> void:
	var c := s.crates
	var so := s.soldiers
	var half_depth := s.registry.obstacles.depth * 0.5
	for i in c.count:
		if c.hp[i] <= 0.0 or c.z[i] + half_depth < -s.max_unit_radius:
			continue
		var x0 := c.x[i] - c.half_width[i]
		var x1 := c.x[i] + c.half_width[i]
		var z0 := c.z[i] - half_depth
		var z1 := c.z[i] + half_depth
		for j in so.count:
			var r := s.unit_radius[so.type_id[j]]
			var sx := so.pos_x[j]
			var sz := so.pos_z[j]
			if (
				sx + r > x0
				and sx - r < x1
				and sz + r > z0
				and sz - r < z1
				and so.touch_trap(j, s.step_index)
			):
				so.hp[j] = 0.0


static func _tick_buffs(s: SimState) -> void:
	s.buff_spd_left = maxf(s.buff_spd_left - SimState.DT, 0.0)
	if s.buff_spd_left <= 0.0:
		s.buff_spd = 0.0
	s.buff_atk_left = maxf(s.buff_atk_left - SimState.DT, 0.0)
	if s.buff_atk_left <= 0.0:
		s.buff_atk = 0.0


## A row of barrels evenly across the lane with a gap narrower than a soldier between them.
static func _spawn_row(s: SimState) -> void:
	var o := s.registry.obstacles
	var n := s.rng.range_int(GATE, o.row_min, o.row_max)
	var slot := s.battle.lane_width / float(n)
	var half := o.barrel_width(s.battle.lane_width, n) * 0.5
	var z := s.battle.spawn_z + s.scroll_speed * s.barrel_lead
	var early := s.crates_scheduled - s.pending_crates < o.early_rows
	var offered := _offer_slot(s, o, n, early, z)
	for k in n:
		var x := -s.half_lane() + slot * (k + 0.5)
		var hp := o.hp_base * s.hp_scale()
		hp *= s.rng.range_float(GATE, 1.0 - o.hp_spread, 1.0 + o.hp_spread)
		var kind := CrateReward.Kind.NONE
		var bomb := not early and _roll(s, o.explosive_chance)
		if not bomb and (early or s.rng.next_float(GATE) < o.reward_chance):
			kind = _draw_reward(s, o, early)
		if k == offered:
			# Set after the slot's own draws, so the offer never shifts the random sequence.
			kind = CrateReward.Kind.WEAPON
			bomb = false
		if kind == CrateReward.Kind.WEAPON:
			s.weapons_offered += 1
			s.early_weapons += 1 if early else 0
		var i := s.crates.add(x, half, z, maxf(hp, 1.0), kind, _amount(s, o, kind))
		s.crates.explosive[i] = 1 if bomb else 0


## The slot of a row that is made a weapon barrel whatever it draws, or -1 (P4-A4.5, D31): the
## middle one of the first later row that reaches the squad by weapon_offer_by, in a run that has
## placed no weapon barrel yet. It is a barrel to aim at and break like any other, offered once:
## missing it brings no second one.
static func _offer_slot(s: SimState, o: ObstaclesDef, n: int, early: bool, z: float) -> int:
	if early or s.weapons_offered > 0:
		return -1
	var arrival := s.level_time
	if s.scroll_speed > 0.0:
		arrival -= z / s.scroll_speed
	if arrival > o.weapon_offer_by or not _weapon_can_rise(s):
		return -1
	return n / 2


## A chance roll that draws nothing when the chance is off, so data without the feature keeps its
## random sequence.
static func _roll(s: SimState, chance: float) -> bool:
	return chance > 0.0 and s.rng.next_float(GATE) < chance


static func _amount(s: SimState, o: ObstaclesDef, kind: int) -> float:
	match kind:
		CrateReward.Kind.COUNT:
			return maxf(1.0, roundf(o.count_ratio * GateRowSim.effective_head_count(s)))
		CrateReward.Kind.SPD, CrateReward.Kind.ATK:
			return o.buff_amount
	return 0.0


## One draw whatever is left out, so a rule that bars the weapon never shifts the random sequence.
static func _draw_reward(s: SimState, o: ObstaclesDef, early: bool) -> int:
	var skipped := -1 if _weapon_can_rise(s) else CrateReward.Kind.WEAPON
	if early and s.early_weapons >= o.early_weapon_max:
		skipped = CrateReward.Kind.WEAPON
	var total := 0.0
	for kind in CrateReward.KIND_COUNT:
		if kind != skipped:
			total += o.reward_weight[kind]
	var roll := s.rng.next_float(GATE) * total
	var last := CrateReward.Kind.NONE
	for kind in CrateReward.KIND_COUNT:
		if kind == skipped or o.reward_weight[kind] <= 0.0:
			continue
		last = kind
		roll -= o.reward_weight[kind]
		if roll < 0.0:
			return kind
	return last


## Whether one more weapon barrel would still raise the weapon when broken: the tiers left, less
## the weapon barrels already on the lane. Without this a barrel shows an upgrade and gives nothing.
static func _weapon_can_rise(s: SimState) -> bool:
	var c := s.crates
	var left := s.battle.weapon_look.size() - 1 - s.weapon_tier
	for i in c.count:
		if c.reward[i] == CrateReward.Kind.WEAPON and c.hp[i] > 0.0:
			left -= 1
	return left > 0
