class_name BossMotion
extends RefCounted
## How the boss moves between attacks (P4-A, ARCHITECTURE.md 4.13, 4.15): it walks in, then closes
## in on the army a step at a time and strafes, easing in and out of each move, holding a moment
## between moves. With `motion.track` (P4-A2) each move heads for the squad and re-aims while the
## squad drifts away; otherwise it picks places across the lane. It never comes closer than
## near_gap, so moving never hurts anyone. After a charge or a jump it backs off to a middle
## distance, not home; after a smash it stays close. Only runs while the boss rests.

enum Move { ENTER, WALK, HOLD }

const STREAM := SimRng.Stream.BOSS


static func start(s: SimState, def: BossDef) -> void:
	s.boss_move = Move.ENTER
	s.boss_move_timer = 0.0
	s.boss_goal_x = s.boss_x
	s.boss_goal_z = def.home_z
	s.boss_vx = 0.0
	s.boss_track_off = 0.0
	s.boss_retarget = 0.0
	# Home's distance from the front row, the first step closes in from.
	s.boss_gap = -def.home_z - def.depth * 0.5


static func run(s: SimState, def: BossDef, front: float) -> void:
	var dt := SimState.DT
	match s.boss_move:
		Move.ENTER:
			if _walk_z(s, def.home_z, def.enter_speed * dt):
				_hold(s, 0.0)
		Move.WALK:
			if _walk(s, def, front):
				_hold(s, _draw(s, def.hold_min, def.hold_max) if def.has_motion else INF)
		Move.HOLD:
			s.boss_move_timer -= dt
			if s.boss_move_timer <= 0.0:
				_next_leg(s, def)


## After an attack: back off to a middle distance and pick a new place across the lane. A smash
## leaves the boss in front of the army, so it stands there a moment instead.
static func after_attack(s: SimState, def: BossDef) -> void:
	s.boss_vx = 0.0
	if def.has_motion and s.boss_attack_kind == BossAttack.Kind.SMASH:
		_hold(s, _draw(s, def.hold_min, def.hold_max))
		return
	if def.has_motion:
		s.boss_gap = _draw(s, def.retreat_min, def.retreat_max)
		s.boss_goal_x = _pick_x(s, def)
	else:
		s.boss_goal_x = s.boss_x
	s.boss_move = Move.WALK


## Where the boss stands, its body inside the lane.
static func x_limit(s: SimState, def: BossDef) -> float:
	return maxf(s.half_lane() - def.width * 0.5, 0.0)


static func _hold(s: SimState, seconds: float) -> void:
	s.boss_move = Move.HOLD
	s.boss_move_timer = seconds
	s.boss_vx = 0.0


## The next walk: somewhere else across the lane, and a step closer while not yet at near_gap.
static func _next_leg(s: SimState, def: BossDef) -> void:
	s.boss_move = Move.WALK
	if not def.has_motion:
		return
	s.boss_goal_x = _pick_x(s, def)
	if s.boss_gap > def.near_gap:
		s.boss_gap = maxf(def.near_gap, s.boss_gap - _draw(s, def.step_min, def.step_max))


## A lane position at least strafe_min_move from where the boss is, uniform over what is left; or,
## tracking, the squad's x plus a fresh offset.
static func _pick_x(s: SimState, def: BossDef) -> float:
	var limit := x_limit(s, def)
	if def.has_track:
		s.boss_track_off = _draw(s, -def.track_offset, def.track_offset)
		s.boss_retarget = def.retarget_min
		return _track_x(s, def)
	var m := def.strafe_min_move
	var left := maxf(s.boss_x - m + limit, 0.0)
	var right := maxf(limit - s.boss_x - m, 0.0)
	if left + right <= 0.0:
		return clampf(s.boss_x, -limit, limit)
	var r := s.rng.range_float(STREAM, 0.0, left + right)
	return -limit + r if r < left else s.boss_x + m + (r - left)


## Where tracking aims: the squad's x plus this leg's offset, the body inside the lane.
static func _track_x(s: SimState, def: BossDef) -> float:
	var limit := x_limit(s, def)
	return clampf(s.squad_x + s.boss_track_off, -limit, limit)


## While walking, re-aims at the squad once it has drifted past the deadband, at most every
## retarget_min seconds: small sways of the squad never make the boss wobble.
static func _retarget(s: SimState, def: BossDef) -> void:
	s.boss_retarget -= SimState.DT
	if s.boss_retarget > 0.0:
		return
	var want := _track_x(s, def)
	if absf(want - s.boss_goal_x) > def.track_deadband:
		s.boss_goal_x = want
		s.boss_retarget = def.retarget_min


static func _draw(s: SimState, low: float, high: float) -> float:
	return s.rng.range_float(STREAM, low, high) if high > low else low


## One step towards the walk's goal; true once there.
static func _walk(s: SimState, def: BossDef, front: float) -> bool:
	var dt := SimState.DT
	var goal_z := def.home_z
	if def.has_motion:
		goal_z = front - s.boss_gap - def.depth * 0.5
	s.boss_goal_z = goal_z
	if def.has_track:
		_retarget(s, def)
	var forward := goal_z > s.boss_z
	var speed := (
		def.approach_speed[s.boss_phase] if def.has_motion and forward else def.return_speed
	)
	var z_there := _walk_z(s, goal_z, speed * dt)
	var x_there := _strafe(s, def)
	return z_there and x_there


## Eases boss_x towards boss_goal_x: accelerates up to the phase's strafe speed and brakes so it
## stops on the goal (v^2 <= 2 a d). True once there.
static func _strafe(s: SimState, def: BossDef) -> bool:
	var d := s.boss_goal_x - s.boss_x
	if absf(d) <= 1e-3 and absf(s.boss_vx) <= def.strafe_accel * SimState.DT:
		s.boss_x = s.boss_goal_x
		s.boss_vx = 0.0
		return true
	if not def.has_motion:
		return true
	var a := def.strafe_accel
	# Brakes for the distance left after this step's travel, or the last step overshoots the
	# sqrt profile and stops dead.
	var left := maxf(absf(d) - absf(s.boss_vx) * SimState.DT, 0.0)
	var want := signf(d) * minf(def.strafe_speed[s.boss_phase], sqrt(2.0 * a * left))
	s.boss_vx = move_toward(s.boss_vx, want, a * SimState.DT)
	var step := s.boss_vx * SimState.DT
	if absf(step) >= absf(d) and signf(step) == signf(d):
		s.boss_x = s.boss_goal_x
		s.boss_vx = 0.0
		return true
	s.boss_x += step
	return false


## Moves boss_z towards z by at most `step`; true once there.
static func _walk_z(s: SimState, z: float, step: float) -> bool:
	var dz := z - s.boss_z
	if absf(dz) <= step:
		s.boss_z = z
		return true
	s.boss_z += signf(dz) * step
	return false
