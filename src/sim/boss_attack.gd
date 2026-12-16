class_name BossAttack
extends RefCounted
## The boss's attacks (P4-A, ARCHITECTURE.md 4.13): rest, pick an attack, warn, charge down a
## strip or leap onto a circle, recover. Everything the warning shows (kind, place, size, share of
## the field, length) is locked when it starts, so a phase change or the enrage never alters a
## warning already on screen. One attack at a time, so warnings never overlap.

enum Kind { CHARGE, JUMP }
## SimInput.boss_attack: AUTO follows the rules below; the others force one kind (debug).
enum Force { AUTO, CHARGE, JUMP }

const STATE := BossSim.State


## The first rest is first_cooldown long, so the boss shows its attack early in the fight.
static func rest(s: SimState, def: BossDef) -> void:
	s.boss_state = STATE.REST
	if s.boss_attacks == 0:
		s.boss_timer = def.first_cooldown
	else:
		s.boss_timer = def.rest_seconds(s.boss_phase, s.boss_time)


static func run(s: SimState, def: BossDef, front: float) -> void:
	var dt := SimState.DT
	match s.boss_state:
		STATE.REST:
			s.boss_timer -= dt
			if s.boss_timer <= 0.0:
				_warn(s, def, choose(s, def), front)
		STATE.TELEGRAPH:
			if s.boss_attack_kind == Kind.CHARGE:
				# Slide onto the warned line so the charge runs exactly where the warning was shown,
				# and back out to the start line, so the charge always crosses the army's front.
				var share := minf(dt / maxf(s.boss_timer, dt), 1.0)
				s.boss_x += (s.boss_target_x - s.boss_x) * share
				s.boss_z += (s.boss_target_z - s.boss_z) * share
			s.boss_timer -= dt
			if s.boss_timer <= 0.0:
				_strike(s)
		STATE.CHARGE:
			_charge(s, def)
		STATE.JUMP:
			_jump(s, def)
		STATE.RECOVER:
			s.boss_timer -= dt
			if s.boss_timer <= 0.0:
				rest(s, def)
				BossMotion.after_attack(s, def)


## Never the same attack twice in a row (with two kinds the first two attacks are one of each, the
## first drawn from the boss's stream); only the lane-wide charge once fully enraged (D25).
static func choose(s: SimState, def: BossDef) -> Kind:
	if s.boss_debug_attack == Force.CHARGE or not def.has_jump:
		return Kind.CHARGE
	if s.boss_debug_attack == Force.JUMP:
		return Kind.JUMP
	if def.fully_enraged(s.boss_time):
		return Kind.CHARGE
	if s.boss_attack_kind < 0:
		return Kind.JUMP if s.rng.range_int(SimRng.Stream.BOSS, 0, 1) == 1 else Kind.CHARGE
	return Kind.CHARGE if s.boss_attack_kind == Kind.JUMP else Kind.JUMP


## The boss died: drop any warning or attack still to land.
static func cancel(s: SimState) -> void:
	var pending := (
		s.boss_state == STATE.TELEGRAPH
		or s.boss_state == STATE.CHARGE
		or s.boss_state == STATE.JUMP
	)
	if not pending:
		return
	s.boss_state = STATE.REST
	s.boss_timer = 0.0
	s.events.push(SimEventBuffer.Kind.BOSS_ATTACK_CANCELLED, s.boss_x, s.boss_z, 0.0, -1)


## Locks everything the warning shows. A charge is aimed so both the body and the strip stay on
## the lane (an enraged lane-wide strip aimed at a squad hugging a wall still covers the far side);
## a jump lands where the squad stands, its body kept on the lane.
static func _warn(s: SimState, def: BossDef, kind: Kind, front: float) -> void:
	var phase := s.boss_phase
	s.boss_attack_kind = kind
	s.boss_attack_phase = phase
	s.boss_attacks += 1
	s.boss_vx = 0.0
	s.boss_state = STATE.TELEGRAPH
	if kind == Kind.CHARGE:
		s.boss_strip = def.strip_width_at(phase, s.boss_time)
		var limit := maxf(s.half_lane() - maxf(def.width, s.boss_strip) * 0.5, 0.0)
		s.boss_target_x = clampf(s.squad_x, -limit, limit)
		s.boss_target_z = minf(s.boss_z, _charge_start_z(def, front))
		s.boss_hit_ratio = def.hit_ratio_at(phase, s.boss_time)
		s.boss_timer = def.warning_seconds(phase, s.boss_time)
	else:
		s.boss_strip = def.jump_radius[phase]
		var limit := BossMotion.x_limit(s, def)
		s.boss_target_x = clampf(s.squad_x, -limit, limit)
		s.boss_target_z = front + def.jump_reach
		s.boss_hit_ratio = def.jump_hit_ratio[phase]
		s.boss_timer = def.jump_warning_seconds(phase, s.boss_time)
	s.boss_warn_total = s.boss_timer
	var event := SimEventBuffer.Kind.BOSS_TELEGRAPH
	if kind == Kind.JUMP:
		event = SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH
	s.events.push(event, s.boss_target_x, s.boss_target_z, s.boss_timer, phase)


## Where a charge starts from: no nearer than near_gap to the army (home for a boss that does not
## move). The rest can end while the boss is still backing out of the army after the last attack,
## or not backing out at all under the debug hold; a charge started there would never cross z = 0.
static func _charge_start_z(def: BossDef, front: float) -> float:
	var behind := -def.depth * 0.5 - 0.1
	if def.has_motion:
		return minf(front - def.near_gap - def.depth * 0.5, behind)
	return minf(def.home_z, behind)


static func _strike(s: SimState) -> void:
	if s.boss_attack_kind == Kind.CHARGE:
		s.boss_x = s.boss_target_x
		s.boss_z = s.boss_target_z
		s.boss_state = STATE.CHARGE
		return
	s.boss_state = STATE.JUMP
	s.boss_from_x = s.boss_x
	s.boss_from_z = s.boss_z
	s.boss_jump_t = 0.0


## Runs towards the squad; the step its front crosses the squad's front line (z = 0) the charge
## lands, then it runs on to charge_end_z and recovers there.
static func _charge(s: SimState, def: BossDef) -> void:
	var front_before := s.boss_z + def.depth * 0.5
	s.boss_z += def.charge_speed[s.boss_attack_phase] * SimState.DT
	if front_before < 0.0 and s.boss_z + def.depth * 0.5 >= 0.0:
		var knocked := BossStrike.charge(s)
		s.events.push(
			SimEventBuffer.Kind.BOSS_CHARGE_HIT, s.boss_target_x, 0.0, knocked, s.boss_attack_phase
		)
	if s.boss_z >= def.charge_end_z:
		s.boss_z = def.charge_end_z
		_recover(s, def.recover[s.boss_attack_phase])


## Flies in a straight line over the ground (the height is only drawn) and lands once.
static func _jump(s: SimState, def: BossDef) -> void:
	var phase := s.boss_attack_phase
	s.boss_jump_t += SimState.DT
	var f := minf(s.boss_jump_t / def.jump_airtime[phase], 1.0)
	s.boss_x = lerpf(s.boss_from_x, s.boss_target_x, f)
	s.boss_z = lerpf(s.boss_from_z, s.boss_target_z, f)
	if f < 1.0:
		return
	var knocked := BossStrike.jump(s)
	s.events.push(
		SimEventBuffer.Kind.BOSS_JUMP_LANDED, s.boss_target_x, s.boss_target_z, knocked, phase
	)
	_recover(s, def.jump_recover[phase])


static func _recover(s: SimState, seconds: float) -> void:
	s.boss_state = STATE.RECOVER
	s.boss_timer = seconds
	if seconds <= 0.0:
		# A zero recovery still passes through RECOVER for one step, so every attack ends the same way.
		s.boss_timer = SimState.DT * 0.5
