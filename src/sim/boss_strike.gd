class_name BossStrike
extends RefCounted
## Who a landing boss attack knocks out (GAME_BALANCE 7, ARCHITECTURE.md 4.13, 4.15): only
## soldiers in the warned area, at most boss_hit_ratio of the field, but at least one when anyone
## is inside: without that a squad too small to lose a share and too weak to hurt the boss would
## fight forever. CleanupSim removes them and refills from the reserve. land() is the attack's one
## and only resolution; BossDodge counts with the same targets() and cap() for its estimate, so
## the estimate and the real loss always follow the same rule.


## Resolves the locked attack: knocks out its targets up to the cap. Returns how many fell.
static func land(s: SimState) -> int:
	if s.invincible:
		return 0
	var hit := targets(s)
	var knocked := mini(hit.size(), cap(s))
	for k in knocked:
		s.soldiers.hp[hit[k]] = 0.0
	return knocked


## Most soldiers the attack under way may take from the field as it is now.
static func cap(s: SimState) -> int:
	return maxi(1, floori(s.soldiers.count * s.boss_hit_ratio + 1e-6))


## Living soldiers inside the locked area, in the order they fall.
static func targets(s: SimState) -> Array[int]:
	match s.boss_attack_kind:
		BossAttack.Kind.JUMP:
			return _circle(s)
		BossAttack.Kind.SMASH:
			return _rect(s)
	return _strip(s)


## The warned strip around boss_target_x, front rows first.
static func _strip(s: SimState) -> Array[int]:
	var so := s.soldiers
	var half := s.boss_strip * 0.5
	var hit: Array[int] = []
	for i in so.count:
		if (
			so.hp[i] > 0.0
			and absf(so.pos_x[i] - s.boss_target_x) <= half + s.unit_radius[so.type_id[i]]
		):
			hit.append(i)
	_front_first(so, hit)
	return hit


## The warned circle of radius boss_strip around the landing point, nearest first.
static func _circle(s: SimState) -> Array[int]:
	var so := s.soldiers
	var centre := Vector2(s.boss_target_x, s.boss_target_z)
	var hit: Array[int] = []
	var distance := PackedFloat32Array()
	distance.resize(so.count)
	for i in so.count:
		distance[i] = Vector2(so.pos_x[i], so.pos_z[i]).distance_to(centre)
		if so.hp[i] > 0.0 and distance[i] <= s.boss_strip + s.unit_radius[so.type_id[i]]:
			hit.append(i)
	hit.sort_custom(
		func(a: int, b: int) -> bool:
			if distance[a] != distance[b]:
				return distance[a] < distance[b]
			return a < b
	)
	return hit


## The warned rectangle of the smash: boss_strip wide around boss_target_x, from boss_target_z
## (the boss's front when warned) smash_depth towards the army; the rows nearest the boss first.
static func _rect(s: SimState) -> Array[int]:
	var so := s.soldiers
	var half := s.boss_strip * 0.5
	var near := s.boss_target_z
	var far := near + s.boss_def().smash_depth[s.boss_attack_phase]
	var hit: Array[int] = []
	for i in so.count:
		if in_rect(s, i, s.boss_target_x, half, near, far):
			hit.append(i)
	_front_first(so, hit)
	return hit


## Whether living soldier i touches the rectangle |x - cx| <= half, near <= z <= far.
static func in_rect(s: SimState, i: int, cx: float, half: float, near: float, far: float) -> bool:
	var so := s.soldiers
	var r := s.unit_radius[so.type_id[i]]
	return (
		so.hp[i] > 0.0
		and absf(so.pos_x[i] - cx) <= half + r
		and so.pos_z[i] >= near - r
		and so.pos_z[i] <= far + r
	)


static func _front_first(so: SoldierStore, hit: Array[int]) -> void:
	hit.sort_custom(
		func(a: int, b: int) -> bool:
			if so.pos_z[a] != so.pos_z[b]:
				return so.pos_z[a] < so.pos_z[b]
			return a < b
	)
