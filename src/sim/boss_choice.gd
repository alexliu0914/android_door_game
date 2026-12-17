class_name BossChoice
extends RefCounted
## Which attack comes next (P4-A2, ARCHITECTURE.md 4.15). The candidates are the charge, the jump
## (if the boss has one) and the smash (if the boss has one and is close enough for its rectangle
## to cover a soldier); the kind of the last attack is left out, and one is drawn from the BOSS
## stream by the phase's weights. Nothing left (or no weight) falls back to the charge, which can
## always come. Fully enraged, only the lane-wide charge (D25). Nothing here moves the boss.

const KIND := BossAttack.Kind
const FORCE := BossAttack.Force
## Returned when the forced smash is not possible yet: the boss keeps resting and closing in.
const WAIT := -1


static func choose(s: SimState, def: BossDef, front: float) -> int:
	s.boss_smash_ready = def.has_smash and BossSmash.possible(s, def, front)
	match s.boss_debug_attack:
		FORCE.CHARGE:
			return KIND.CHARGE
		FORCE.JUMP:
			return KIND.JUMP if def.has_jump else KIND.CHARGE
		FORCE.SMASH:
			if not def.has_smash:
				return KIND.CHARGE
			return KIND.SMASH if s.boss_smash_ready else WAIT
	if def.fully_enraged(s.boss_time):
		return KIND.CHARGE
	var weights := PackedFloat32Array([0.0, 0.0, 0.0])
	weights[KIND.CHARGE] = def.choice_weight(s.boss_phase, KIND.CHARGE)
	if def.has_jump:
		weights[KIND.JUMP] = def.choice_weight(s.boss_phase, KIND.JUMP)
	if s.boss_smash_ready:
		weights[KIND.SMASH] = def.choice_weight(s.boss_phase, KIND.SMASH)
	if s.boss_attack_kind >= 0:
		weights[s.boss_attack_kind] = 0.0
	return _draw(s, weights)


## One kind by weight; a single candidate is taken without a draw, so the stream only moves when
## there is a real choice.
static func _draw(s: SimState, weights: PackedFloat32Array) -> int:
	var total := 0.0
	var last := -1
	var candidates := 0
	for kind in weights.size():
		if weights[kind] > 0.0:
			total += weights[kind]
			last = kind
			candidates += 1
	if candidates == 0:
		return KIND.CHARGE
	if candidates == 1:
		return last
	var r := s.rng.range_float(SimRng.Stream.BOSS, 0.0, total)
	for kind in weights.size():
		if weights[kind] > 0.0 and r < weights[kind]:
			return kind
		r -= weights[kind]
	# r == total exactly.
	return last
