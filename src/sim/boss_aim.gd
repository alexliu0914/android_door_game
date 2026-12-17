class_name BossAim
extends RefCounted
## Boss-fight aim (P4-A3, D28, ARCHITECTURE.md 4.16). While the boss can be hit, a soldier turns
## each volley, at the moment it fires, towards the boss's ground position (x, z), at most
## max_deg off straight ahead. The bullet keeps that direction (ProjectileStore.drift): no homing,
## no lead. Nothing is stored: the aim follows from positions the sim already has, so the view
## can work out the same direction for the soldiers' bodies.

## Below this many metres of the boss's centre lying ahead of a soldier, the boss counts as
## beside it, and the shot stays straight: an aim from almost level would be all sideways.
const MIN_AHEAD := 0.05
## A fan pellet's total angle is kept within this, so its drift (a tangent) stays finite.
const MAX_TOTAL_DEG := 80.0


## tan of the aim limit this step, 0 when soldiers shoot straight (no boss to hit, or 0 degrees).
static func limit(s: SimState) -> float:
	if not BossSim.is_target(s):
		return 0.0
	var deg := s.boss_debug_aim if s.boss_debug_aim >= 0.0 else s.battle.boss_aim_max_deg
	return tan(deg_to_rad(deg))


## Sideways metres per metre along -z for a soldier at (x, z) aiming at a boss at (bx, bz), within
## +-max_drift. A boss beside or behind the soldier leaves the shot straight (0): never backwards.
static func drift(x: float, z: float, bx: float, bz: float, max_drift: float) -> float:
	var ahead := z - bz
	if max_drift <= 0.0 or ahead <= MIN_AHEAD:
		return 0.0
	return clampf((bx - x) / ahead, -max_drift, max_drift)


## A fan pellet's drift around the aimed direction: the angles add.
static func turn(aim: float, pellet: float) -> float:
	if aim == 0.0 or pellet == 0.0:
		return aim + pellet
	var angle := atan(aim) + atan(pellet)
	var cap := deg_to_rad(MAX_TOTAL_DEG)
	return tan(clampf(angle, -cap, cap))
