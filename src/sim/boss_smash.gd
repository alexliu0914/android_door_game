class_name BossSmash
extends RefCounted
## The ground smash (P4-A2, ARCHITECTURE.md 4.15): close in front of the army the boss rears up
## while an orange-red rectangle marks the ground from its front towards the army, then slams it
## down. The rectangle is locked when the warning starts (it never follows the squad), lies inside
## the lane, and lands once, when the warning ends; only soldiers inside it are hit.


## Whether the smash can come now: the boss's front stands no further than smash.max_gap before the
## army's front (and not inside the army, as it is while backing out after a charge or a jump), and
## the rectangle it would warn covers at least one soldier.
static func possible(s: SimState, def: BossDef, front: float) -> bool:
	var gap := front - (s.boss_z + def.depth * 0.5)
	if gap < 0.0 or gap > def.smash_max_gap:
		return false
	var phase := s.boss_phase
	var width := def.smash_width[phase]
	var cx := centre_x(s, s.boss_x, width)
	var near := s.boss_z + def.depth * 0.5
	var far := near + def.smash_depth[phase]
	for i in s.soldiers.count:
		if BossStrike.in_rect(s, i, cx, width * 0.5, near, far):
			return true
	return false


## The rectangle's centre for a boss at x: in front of the body, moved in from a wall so the whole
## rectangle lies on the lane (the far side always stays open to dodge into).
static func centre_x(s: SimState, x: float, width: float) -> float:
	var limit := maxf(s.half_lane() - width * 0.5, 0.0)
	return clampf(x, -limit, limit)


## Locks the warning: centre, near edge (the boss's front), width, share and length.
static func warn(s: SimState, def: BossDef) -> void:
	var phase := s.boss_attack_phase
	s.boss_strip = def.smash_width[phase]
	s.boss_target_x = centre_x(s, s.boss_x, s.boss_strip)
	s.boss_target_z = s.boss_z + def.depth * 0.5
	s.boss_hit_ratio = def.smash_hit_ratio[phase]
	s.boss_timer = def.smash_warning_seconds(phase, s.boss_time)


## Far edge of the locked rectangle.
static func far_z(s: SimState) -> float:
	return s.boss_target_z + s.boss_def().smash_depth[s.boss_attack_phase]
