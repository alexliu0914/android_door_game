class_name CleanupSim
extends RefCounted
## Step 8: removes enemies and soldiers at 0 hp with an event each, keeps the combo count and the
## army's peak, then checks for defeat. In the boss fight the reserve no longer fills a fallen
## soldier's place at once: BossRefill sends it later, and once to an emptied field (P4-A5).


static func run(s: SimState) -> void:
	s.combo_timer = maxf(s.combo_timer - SimState.DT, 0.0)
	if s.combo_timer <= 0.0:
		s.combo = 0
	var e := s.enemies
	var i := e.count - 1
	while i >= 0:
		if e.hp[i] <= 0.0:
			s.events.push(
				SimEventBuffer.Kind.ENEMY_KILLED, e.pos_x[i], e.pos_z[i], 0.0, e.type_id[i]
			)
			s.kills += 1
			_count_combo(s)
			e.remove(i)
		i -= 1
	var so := s.soldiers
	var deaths := 0
	i = so.count - 1
	while i >= 0:
		if so.hp[i] <= 0.0:
			var x := so.pos_x[i]
			var z := so.pos_z[i]
			var type := so.type_id[i]
			# The view follows a refill growing back by its ident (BossFeedback): later removals in
			# this loop may swap it to another index.
			var refill := _replace_or_remove(s, i)
			s.events.push(SimEventBuffer.Kind.SOLDIER_KILLED, x, z, float(refill), type)
			deaths += 1
		i -= 1
	s.peak_soldiers = maxi(s.peak_soldiers, ArmyOps.total_soldiers(s))
	# A boss that died this step wins the run even if the army fell in the same step.
	if s.boss_active and s.boss_hp <= 0.0:
		s.boss_active = false
		s.phase = SimWorld.Phase.WON
		s.events.push(SimEventBuffer.Kind.RUN_ENDED, s.boss_x, s.boss_z, 0.0, SimWorld.Phase.WON)
		return
	var wiped := s.boss_active and BossRefill.run(s, deaths)
	if wiped or (so.count == 0 and ArmyOps.reserve_total(s) == 0):
		s.phase = SimWorld.Phase.LOST
		s.events.push(SimEventBuffer.Kind.RUN_ENDED, s.squad_x, 0.0, 0.0, SimWorld.Phase.LOST)


## A kill within the combo window of the last one extends the combo, otherwise starts a new one.
static func _count_combo(s: SimState) -> void:
	s.combo += 1
	s.combo_timer = s.battle.combo_window
	s.best_combo = maxi(s.best_combo, s.combo)


## A fallen soldier is replaced where it stood by one from the reserve, so a same-type refill
## moves nobody; a different type has to find its row, so the formation is re-laid out. Returns
## the newcomer's ident (SoldierStore.ident), or 0 when no reserve filled the place.
static func _replace_or_remove(s: SimState, i: int) -> int:
	var so := s.soldiers
	# The boss fight refills late and from the rear (BossRefill, P4-A5).
	var type := -1 if s.boss_active else ArmyOps.take_refill(s, so.type_id[i])
	if type < 0:
		so.remove(i)
		s.formation_dirty = true
		return 0
	if type != so.type_id[i]:
		so.type_id[i] = type
		s.formation_dirty = true
	so.hp[i] = s.registry.units[type].hp
	so.fire_timer[i] = 0.0
	return so.renew(i)
