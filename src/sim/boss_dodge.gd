class_name BossDodge
extends RefCounted
## Dodge feedback (P4-A2, ARCHITECTURE.md 4.15): when a warning starts, the soldiers the attack
## would take were the army to stay as it stands are counted with BossStrike's own rule; when it
## lands the real loss is compared with that and, at most once an attack, BOSS_DODGED reports a
## perfect dodge (nothing lost) or a dodge (at most dodge_partial_share of it lost). Feedback only:
## nothing in the sim reads it back, and it gives no reward.

enum Result { PERFECT, PARTIAL }


## Locks the estimate with the warning. A strip as wide as the lane cannot be dodged at all.
static func on_warn(s: SimState) -> void:
	s.boss_expected_loss = mini(BossStrike.targets(s).size(), BossStrike.cap(s))
	s.boss_warn_squad_x = s.squad_x
	s.boss_dodgeable = not (
		s.boss_attack_kind == BossAttack.Kind.CHARGE and s.boss_strip >= s.battle.lane_width
	)


## The attack landed and took `knocked`: report a dodge if there was one to report.
static func on_land(s: SimState, knocked: int) -> void:
	var result := judge(s, knocked)
	if result >= 0:
		s.events.push(
			SimEventBuffer.Kind.BOSS_DODGED, s.squad_x, 0.0, float(s.boss_expected_loss), result
		)


## Result of the attack that just landed, or -1 for none: not for an attack that could not hit or
## not be dodged, nor under the debug invincibility, nor when the squad never moved (the formation
## settling by itself is no dodge).
static func judge(s: SimState, knocked: int) -> int:
	var def := s.boss_def()
	if s.invincible or not s.boss_dodgeable or s.boss_expected_loss <= 0:
		return -1
	if absf(s.squad_x - s.boss_warn_squad_x) < def.dodge_min_move:
		return -1
	if knocked == 0:
		return Result.PERFECT
	if knocked <= s.boss_expected_loss * def.dodge_partial_share + 1e-6:
		return Result.PARTIAL
	return -1
