class_name WeaponSim
extends RefCounted
## Step 5: soldiers fire straight ahead (-z) when an enemy on their bullet's path is within
## range. A full ProjectileStore holds fire (ARCHITECTURE.md 4.3) and counts the overflow.


static func run(s: SimState) -> void:
	_update_column_front(s)
	var so := s.soldiers
	var timer := so.fire_timer
	var sx := so.pos_x
	var sz := so.pos_z
	var stype := so.type_id
	var front := s.column_front
	var grid := s.enemy_grid
	var columns := grid.columns
	var dt := SimState.DT
	var reach := s.max_enemy_radius
	for i in so.count:
		var t := timer[i] - dt
		if t > 0.0:
			timer[i] = t
			continue
		var type := stype[i]
		var x := sx[i]
		var z := sz[i]
		var span := grid.column_span(s.unit_projectile_radius[type] + reach)
		var col := grid.column_of(x)
		var nearest := z - s.unit_range[type]
		var in_range := false
		for c in range(maxi(col - span, 0), mini(col + span, columns - 1) + 1):
			var f := front[c]
			if f >= nearest and f <= z:
				in_range = true
				break
		if not in_range:
			timer[i] = 0.0
			continue
		if not _fire(s, type, x, z):
			s.projectile_overflow += 1
			timer[i] = 0.0
			continue
		timer[i] = maxf(t + s.unit_cooldown[type], 0.0)


static func _update_column_front(s: SimState) -> void:
	var front := s.column_front
	front.fill(-INF)
	var grid := s.enemy_grid
	var e := s.enemies
	var ex := e.pos_x
	var ez := e.pos_z
	var ehp := e.hp
	for i in e.count:
		if ehp[i] <= 0.0:
			continue
		var c := grid.column_of(ex[i])
		if ez[i] > front[c]:
			front[c] = ez[i]


## Spawns every shot of one volley, or nothing if they do not all fit.
static func _fire(s: SimState, type: int, x: float, z: float) -> bool:
	var shots := s.unit_shots[type]
	var p := s.projectiles
	if p.count + shots > ProjectileStore.CAPACITY:
		return false
	for k in shots:
		emit_projectile(s, type, x, z)
	s.shots_fired += shots
	return true


static func emit_projectile(s: SimState, type: int, x: float, z: float) -> void:
	s.projectiles.add(
		type,
		x,
		z,
		s.unit_projectile_speed[type],
		s.unit_projectile_radius[type],
		s.unit_damage[type],
		s.unit_range[type]
	)
