class_name BossStrike
extends RefCounted
## Who a landing boss attack knocks out (GAME_BALANCE 7, ARCHITECTURE.md 4.13): only soldiers in
## the warned area, at most boss_hit_ratio of the field, but at least one when anyone is inside:
## without that a squad too small to lose a share and too weak to hurt the boss would fight
## forever. CleanupSim removes them and refills from the reserve. Each call is the attack's one
## and only resolution.


## The warned strip around boss_target_x, front rows first. Returns the soldiers knocked out.
static func charge(s: SimState) -> int:
	var so := s.soldiers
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
	return _knock(s, hit)


## The warned circle of radius boss_strip around the landing point, nearest first.
static func jump(s: SimState) -> int:
	var so := s.soldiers
	var centre := Vector2(s.boss_target_x, s.boss_target_z)
	var hit: Array[int] = []
	var distance := PackedFloat32Array()
	distance.resize(so.count)
	if not s.invincible:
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
	return _knock(s, hit)


static func _knock(s: SimState, hit: Array[int]) -> int:
	var cap := maxi(1, floori(s.soldiers.count * s.boss_hit_ratio + 1e-6))
	var knocked := mini(hit.size(), cap)
	for k in knocked:
		s.soldiers.hp[hit[k]] = 0.0
	return knocked
