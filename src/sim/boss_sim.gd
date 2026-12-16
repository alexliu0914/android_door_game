class_name BossSim
extends RefCounted
## Step 4: the boss (P3-3, P4-A; ARCHITECTURE.md 4.10, 4.13; GAME_DESIGN 7). It walks in, then two
## state machines take turns: BossMotion approaches and strafes while the boss rests, BossAttack
## warns, charges down a strip or leaps onto a circle, and recovers. Only soldiers inside the
## warned area are hit, at most a locked share of the field, so moving out in time avoids it.
## Its hit points come from the level (end_power x boss.ttk).

## The attack state machine; ENTER until the boss has walked in.
enum State { ENTER, REST, TELEGRAPH, CHARGE, JUMP, RECOVER }


## Puts the boss on the field at the start of the boss fight.
static func spawn(s: SimState) -> void:
	var def := s.boss_def()
	s.boss_active = true
	s.boss_max_hp = s.level.boss_hp(ArmyOps.lasting_power(s))
	s.boss_hp = s.boss_max_hp
	s.boss_phase = 0
	s.boss_state = State.ENTER
	s.boss_x = 0.0
	# From the spawn line, or just behind home if home lies further out.
	s.boss_z = minf(s.battle.spawn_z, def.home_z - def.depth)
	s.boss_prev_x = s.boss_x
	s.boss_prev_z = s.boss_z
	s.boss_timer = 0.0
	s.boss_target_x = 0.0
	s.boss_target_z = 0.0
	s.boss_attack_phase = 0
	s.boss_attack_kind = -1
	s.boss_strip = 0.0
	s.boss_hit_ratio = 0.0
	s.boss_warn_total = 0.0
	s.boss_jump_t = 0.0
	s.boss_attacks = 0
	s.boss_time = 0.0
	BossMotion.start(s, def)
	s.events.push(SimEventBuffer.Kind.BOSS_SPAWNED, s.boss_x, s.boss_z, s.boss_max_hp, 0)


static func run(s: SimState) -> void:
	if not is_target(s):
		return
	s.boss_prev_x = s.boss_x
	s.boss_prev_z = s.boss_z
	var def := s.boss_def()
	s.boss_time += SimState.DT
	var front := army_front(s)
	if s.boss_state == State.ENTER:
		BossMotion.run(s, def, front)
		if s.boss_move != BossMotion.Move.ENTER:
			BossAttack.rest(s, def)
		return
	BossAttack.run(s, def, front)
	if s.boss_state == State.REST and not s.boss_debug_hold:
		BossMotion.run(s, def, front)


## Whether the boss is on the field and can be hit.
static func is_target(s: SimState) -> bool:
	return s.boss_active and s.boss_hp > 0.0


## Bullet damage; crossing a phase threshold starts the next phase (its numbers apply from the
## next attack on). The killing blow cancels the attack under way, so nothing lands after death.
static func damage(s: SimState, amount: float, x: float, z: float) -> void:
	s.boss_hp = maxf(s.boss_hp - amount, 0.0)
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)
	var thresholds := s.boss_def().phase_thresholds
	while (
		s.boss_phase < thresholds.size() and s.boss_hp <= s.boss_max_hp * thresholds[s.boss_phase]
	):
		s.boss_phase += 1
		s.events.push(
			SimEventBuffer.Kind.BOSS_PHASE_CHANGED, s.boss_x, s.boss_z, s.boss_hp, s.boss_phase
		)
	if s.boss_hp <= 0.0:
		BossAttack.cancel(s)


## The army's front: the foremost living soldier, never behind the formation's front row (z = 0).
static func army_front(s: SimState) -> float:
	var so := s.soldiers
	var front := 0.0
	for i in so.count:
		if so.hp[i] > 0.0 and so.pos_z[i] < front:
			front = so.pos_z[i]
	return front
