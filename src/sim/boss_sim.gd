class_name BossSim
extends RefCounted
## Step 4: the boss (P3-3, ARCHITECTURE.md 4.10, GAME_DESIGN 7). It walks in, then repeats: rest,
## warn a strip of the lane, charge down it, walk back. Only soldiers inside the warned strip are
## hit, and one charge takes at most hit_ratio of the field, so moving out of the strip in time
## avoids it entirely. Its hit points come from the level (end_power x boss.ttk).

enum State { ENTER, IDLE, TELEGRAPH, CHARGE, RETURN }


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
	s.boss_attack_phase = 0
	s.boss_strip = 0.0
	s.boss_attacks = 0
	s.boss_time = 0.0
	s.events.push(SimEventBuffer.Kind.BOSS_SPAWNED, s.boss_x, s.boss_z, s.boss_max_hp, 0)


static func run(s: SimState) -> void:
	if not is_target(s):
		return
	s.boss_prev_x = s.boss_x
	s.boss_prev_z = s.boss_z
	var def := s.boss_def()
	var dt := SimState.DT
	s.boss_time += dt
	match s.boss_state:
		State.ENTER:
			if _walk_to(s, def.home_z, def.enter_speed * dt):
				_rest(s, def)
		State.IDLE:
			s.boss_timer -= dt
			if s.boss_timer <= 0.0:
				_warn(s, def)
		State.TELEGRAPH:
			# Slide onto the warned line so the charge runs exactly where the warning was shown.
			s.boss_x += (s.boss_target_x - s.boss_x) * minf(dt / maxf(s.boss_timer, dt), 1.0)
			s.boss_timer -= dt
			if s.boss_timer <= 0.0:
				s.boss_x = s.boss_target_x
				s.boss_state = State.CHARGE
		State.CHARGE:
			_charge(s, def)
		State.RETURN:
			if _walk_to(s, def.home_z, def.return_speed * dt):
				_rest(s, def)


## Whether the boss is on the field and can be hit.
static func is_target(s: SimState) -> bool:
	return s.boss_active and s.boss_hp > 0.0


## Bullet damage; crossing a phase threshold starts the next phase (its numbers apply from the
## next attack on).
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


## The first rest is first_cooldown long, so the boss shows its attack early in the fight.
static func _rest(s: SimState, def: BossDef) -> void:
	s.boss_state = State.IDLE
	if s.boss_attacks == 0:
		s.boss_timer = def.first_cooldown
	else:
		s.boss_timer = def.rest_seconds(s.boss_phase, s.boss_time)


## Aims at the squad, kept far enough from the walls that both the body and the warned strip stay
## on the lane: an enraged lane-wide strip aimed at a squad hugging a wall still covers the far
## side, so it cannot be dodged by running there.
static func _warn(s: SimState, def: BossDef) -> void:
	s.boss_strip = def.strip_width_at(s.boss_phase, s.boss_time)
	var half := maxf(def.width, s.boss_strip) * 0.5
	var limit := maxf(s.half_lane() - half, 0.0)
	s.boss_target_x = clampf(s.squad_x, -limit, limit)
	s.boss_attack_phase = s.boss_phase
	s.boss_attacks += 1
	s.boss_state = State.TELEGRAPH
	s.boss_timer = def.warning_seconds(s.boss_phase, s.boss_time)
	s.events.push(
		SimEventBuffer.Kind.BOSS_TELEGRAPH, s.boss_target_x, 0.0, s.boss_timer, s.boss_phase
	)


## Runs towards the squad; the step its front crosses the squad's front line (z = 0) the charge
## lands, then it runs on to charge_end_z and turns back.
static func _charge(s: SimState, def: BossDef) -> void:
	var front_before := s.boss_z + def.depth * 0.5
	s.boss_z += def.charge_speed[s.boss_attack_phase] * SimState.DT
	if front_before < 0.0 and s.boss_z + def.depth * 0.5 >= 0.0:
		_land(s, def)
	if s.boss_z >= def.charge_end_z:
		s.boss_z = def.charge_end_z
		s.boss_state = State.RETURN


## Knocks out soldiers in the warned strip, front rows first, at most hit_ratio of the field but
## at least one (GAME_BALANCE 7): without that a squad too small to lose a quarter and too weak to
## hurt the boss would fight forever. CleanupSim removes them and refills from the reserve.
static func _land(s: SimState, def: BossDef) -> void:
	var so := s.soldiers
	var phase := s.boss_attack_phase
	var cap := maxi(1, floori(so.count * def.hit_ratio_at(phase, s.boss_time) + 1e-6))
	var half := s.boss_strip * 0.5
	var hit: Array[int] = []
	if not s.invincible:
		for i in so.count:
			if (
				so.hp[i] > 0.0
				and absf(so.pos_x[i] - s.boss_target_x) <= half + s.unit_radius[so.type_id[i]]
			):
				hit.append(i)
	hit.sort_custom(
		func(a: int, b: int) -> bool:
			if so.pos_z[a] != so.pos_z[b]:
				return so.pos_z[a] < so.pos_z[b]
			return a < b
	)
	var knocked := mini(hit.size(), cap)
	for k in knocked:
		so.hp[hit[k]] = 0.0
	s.events.push(SimEventBuffer.Kind.BOSS_CHARGE_HIT, s.boss_target_x, 0.0, knocked, phase)


## Moves boss_z towards z by at most `step`; true once there.
static func _walk_to(s: SimState, z: float, step: float) -> bool:
	var dz := z - s.boss_z
	if absf(dz) <= step:
		s.boss_z = z
		return true
	s.boss_z += signf(dz) * step
	return false
