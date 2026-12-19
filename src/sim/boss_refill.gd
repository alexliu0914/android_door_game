class_name BossRefill
extends RefCounted
## P4-A5 (D32, ARCHITECTURE.md 4.18): how the reserve reaches the field during the boss fight.
## A casualty starts a wait (battle.json boss_refill.wait); after it the reserve trickles in at
## boss_refill.rate soldiers a second until the next casualty. An emptied field gets one emergency
## reinforcement of up to boss_refill.rescue_max; emptied again, the run is lost even with soldiers
## still waiting. Nothing is saved up while waiting, with a full field or with no reserve.
## D33: the first fully enraged charge that takes anyone ends the wait and the trickle for the
## rest of the fight (on_charge_landed()); the reinforcement is unaffected. Before that rule the
## charge and the trickle traded one soldier per charge for as long as the reserve lasted.


## CleanupSim calls this in the boss fight after the dead of the step are gone (`deaths` of them)
## and the boss was found alive. Returns whether the emptied field loses the run now.
static func run(s: SimState, deaths: int) -> bool:
	if deaths > 0:
		_start_wait(s)
	if s.soldiers.count == 0:
		return _empty_field(s)
	if deaths == 0 and not s.boss_refill_stopped:
		_trickle(s)
	return false


## BossAttack calls this when a charge has landed on `knocked` soldiers: a lane-wide one warned
## fully enraged (boss_attack_full, locked with the warning) that took anyone ends the refill.
## Nobody leaves the reserve.
static func on_charge_landed(s: SimState, knocked: int) -> void:
	if knocked <= 0 or not s.boss_attack_full:
		return
	s.boss_refill_stopped = true
	s.boss_refill_wait = 0
	s.boss_refill_credit = 0.0


static func wait_steps(s: SimState) -> int:
	return roundi(s.battle.boss_refill_wait / SimState.DT)


static func _start_wait(s: SimState) -> void:
	if s.boss_refill_stopped:
		return
	s.boss_refill_wait = wait_steps(s)
	s.boss_refill_credit = 0.0


## No reserve: the ordinary defeat (CleanupSim). Otherwise the one reinforcement, or the loss.
static func _empty_field(s: SimState) -> bool:
	var reserve := ArmyOps.reserve_total(s)
	if reserve == 0:
		return false
	var size := mini(s.battle.boss_rescue_max, reserve)
	if s.boss_rescue_used or size <= 0:
		s.front_wiped = true
		return true
	s.boss_rescue_used = true
	s.boss_rescue_size = size
	var by_type := PackedInt32Array()
	by_type.resize(s.reserve_by_type.size())
	for k in size:
		by_type[ArmyOps.take_refill(s, s.battle.squad_unit)] += 1
	for type in by_type.size():
		ArmyOps.add_soldiers(s, type, by_type[type])
	_start_wait(s)
	s.events.push(SimEventBuffer.Kind.BOSS_RESCUE, s.squad_x, 0.0, float(size), 0)
	return false


static func _trickle(s: SimState) -> void:
	if s.boss_refill_wait > 0:
		s.boss_refill_wait -= 1
		return
	var so := s.soldiers
	if so.count >= SoldierStore.CAPACITY or ArmyOps.reserve_total(s) == 0:
		s.boss_refill_credit = 0.0
		return
	s.boss_refill_credit += s.battle.boss_refill_rate * SimState.DT
	while s.boss_refill_credit >= 1.0:
		s.boss_refill_credit -= 1.0
		ArmyOps.add_soldiers(s, ArmyOps.take_refill(s, s.battle.squad_unit), 1)
		if so.count >= SoldierStore.CAPACITY or ArmyOps.reserve_total(s) == 0:
			s.boss_refill_credit = 0.0
