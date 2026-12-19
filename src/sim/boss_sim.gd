class_name BossSim
extends RefCounted
## Step 4: the boss (P3-3, P4-A, P4-A2; ARCHITECTURE.md 4.10, 4.13, 4.15; GAME_DESIGN 7). It
## walks in, then two state machines take turns: BossMotion approaches and strafes while the boss
## rests, BossAttack warns, charges down a strip, leaps onto a circle or smashes a rectangle, and
## recovers. Only soldiers inside the
## warned area are hit, at most a locked share of the field, so moving out in time avoids it.
## Its hit points come from the level (end_power x boss.ttk).

## The attack state machine; ENTER until the boss has walked in.
enum State { ENTER, REST, TELEGRAPH, CHARGE, JUMP, RECOVER }
## Bits of boss_alerts (P4-A2): announced once a fight with BOSS_ENRAGED, whose ival is the bit.
enum Alert { PRESSURE = 1, FULL = 2 }


## Puts the boss on the field at the start of the boss fight.
static func spawn(s: SimState) -> void:
	var def := s.boss_def()
	s.boss_active = true
	s.boss_max_hp = s.level.boss_hp(ArmyOps.lasting_power(s)) * s.battle.boss_hp_mult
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
	s.boss_expected_loss = 0
	s.boss_dodgeable = false
	s.boss_warn_squad_x = 0.0
	s.boss_smash_ready = false
	s.boss_alerts = 0
	s.boss_attack_full = false
	BossMotion.start(s, def)
	s.events.push(SimEventBuffer.Kind.BOSS_SPAWNED, s.boss_x, s.boss_z, s.boss_max_hp, 0)


static func run(s: SimState) -> void:
	if not is_target(s):
		return
	s.boss_prev_x = s.boss_x
	s.boss_prev_z = s.boss_z
	var def := s.boss_def()
	s.boss_time += SimState.DT
	_announce(s, def)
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
## next attack on). A blow that crosses several thresholds reports only the last phase it reached,
## so the view shows one notice and one pause. The killing blow cancels the attack under way, so
## nothing lands after death.
static func damage(s: SimState, amount: float, x: float, z: float) -> void:
	s.boss_hp = maxf(s.boss_hp - amount, 0.0)
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)
	var thresholds := s.boss_def().phase_thresholds
	var before := s.boss_phase
	while (
		s.boss_phase < thresholds.size() and s.boss_hp <= s.boss_max_hp * thresholds[s.boss_phase]
	):
		s.boss_phase += 1
	if s.boss_phase != before:
		s.events.push(
			SimEventBuffer.Kind.BOSS_PHASE_CHANGED, s.boss_x, s.boss_z, s.boss_hp, s.boss_phase
		)
	if s.boss_hp <= 0.0:
		BossAttack.cancel(s)


## Debug commands (P4-A2), through SimInput like every other: knock the boss's hit points down to
## the start of `phase` (0-based; < 0 does nothing) through the ordinary damage path, and move the
## fight's clock on to `seconds` (< 0 does nothing; never backwards).
static func debug(s: SimState, phase: int, seconds: float) -> void:
	if not is_target(s):
		return
	var thresholds := s.boss_def().phase_thresholds
	if phase > s.boss_phase and phase <= thresholds.size():
		damage(s, s.boss_hp - s.boss_max_hp * thresholds[phase - 1], s.boss_x, s.boss_z)
	if seconds >= 0.0:
		s.boss_time = maxf(s.boss_time, seconds)


## Time pressure (the enrage starts) and the full enrage, each announced once a fight.
static func _announce(s: SimState, def: BossDef) -> void:
	var level := def.enrage_level(s.boss_time)
	for bit: int in [Alert.PRESSURE, Alert.FULL]:
		var due := level > 0.0 if bit == Alert.PRESSURE else level >= 1.0
		if due and s.boss_alerts & bit == 0:
			s.boss_alerts |= bit
			s.events.push(SimEventBuffer.Kind.BOSS_ENRAGED, s.boss_x, s.boss_z, 0.0, bit)


## The army's front: the foremost living soldier, never behind the formation's front row (z = 0).
static func army_front(s: SimState) -> float:
	var so := s.soldiers
	var front := 0.0
	for i in so.count:
		if so.hp[i] > 0.0 and so.pos_z[i] < front:
			front = so.pos_z[i]
	return front
