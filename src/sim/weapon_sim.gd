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
	var start := grid.cell_start
	var items := grid.items
	var bands := grid.bands
	var columns := grid.columns
	var ez := s.enemies.pos_z
	var ehp := s.enemies.hp
	var dt := SimState.DT
	var reach := s.max_enemy_radius
	var rate := 1.0 + s.spd_bonus
	var range_mul := 1.0 + s.range_bonus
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
		var band := grid.band_of(z)
		var nearest := z - s.unit_range[type] * range_mul
		var in_range := false
		for c in range(maxi(col - span, 0), mini(col + span, columns - 1) + 1):
			var cell := c * bands + band
			# Earlier bands hold only enemies ahead of the soldier; its own band can also hold
			# enemies that already walked past it, so that one is checked enemy by enemy.
			if band > 0 and front[cell - 1] >= nearest:
				in_range = true
				break
			for k in range(start[cell], start[cell + 1]):
				var ze := ez[items[k]]
				if ze <= z and ze >= nearest and ehp[items[k]] > 0.0:
					in_range = true
					break
			if in_range:
				break
		if not in_range:
			timer[i] = 0.0
			continue
		if not _fire(s, type, x, z):
			s.projectile_overflow += 1
			timer[i] = 0.0
			continue
		timer[i] = maxf(t + s.unit_cooldown[type] / rate, 0.0)


static func _update_column_front(s: SimState) -> void:
	var front := s.column_front
	front.fill(-INF)
	var grid := s.enemy_grid
	var bands := grid.bands
	var e := s.enemies
	var ex := e.pos_x
	var ez := e.pos_z
	var ehp := e.hp
	for i in e.count:
		if ehp[i] <= 0.0:
			continue
		var cell := grid.column_of(ex[i]) * bands + grid.band_of(ez[i])
		if ez[i] > front[cell]:
			front[cell] = ez[i]
	for c in grid.columns:
		var best := -INF
		for cell in range(c * bands, (c + 1) * bands):
			if front[cell] > best:
				best = front[cell]
			front[cell] = best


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
		s.unit_damage[type] * (1.0 + s.atk_bonus),
		s.unit_range[type] * (1.0 + s.range_bonus)
	)
