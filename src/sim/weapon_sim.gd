class_name WeaponSim
extends RefCounted
## Step 5: soldiers fire straight ahead (-z) when an enemy on their bullet's path is within
## range. Volleys merge (ARCHITECTURE.md 4.9); a full ProjectileStore merges into this step's
## bullet of the same cell, and holds fire (counting the overflow) only when there is none.


static func run(s: SimState) -> void:
	_update_column_front(s)
	s.volley_epoch += 1
	var so := s.soldiers
	var timer := so.fire_timer
	var stype := so.type_id
	var dt := SimState.DT
	var rate := 1.0 + s.spd_bonus
	for i in so.count:
		var t := timer[i] - dt
		if t > 0.0:
			timer[i] = t
			continue
		var type := stype[i]
		var x := so.pos_x[i]
		var z := so.pos_z[i]
		if not _enemy_in_range(s, type, x, z):
			timer[i] = 0.0
		elif _fire(s, type, x, z):
			timer[i] = maxf(t + s.unit_cooldown[type] / rate, 0.0)
		else:
			s.projectile_overflow += 1
			timer[i] = 0.0


## Whether a living enemy lies on the bullet's path within range ahead of (x, z).
static func _enemy_in_range(s: SimState, type: int, x: float, z: float) -> bool:
	var grid := s.enemy_grid
	var start := grid.cell_start
	var items := grid.items
	var bands := grid.bands
	var front := s.column_front
	var ez := s.enemies.pos_z
	var ehp := s.enemies.hp
	var span := grid.column_span(s.unit_projectile_radius[type] + s.max_enemy_radius)
	var col := grid.column_of(x)
	var band := grid.band_of(z)
	var nearest := z - s.unit_range[type] * (1.0 + s.range_bonus)
	for c in range(maxi(col - span, 0), mini(col + span, grid.columns - 1) + 1):
		var cell := c * bands + band
		# Earlier bands hold only enemies ahead of the soldier; its own band can also hold
		# enemies that already walked past it, so that one is checked enemy by enemy.
		if band > 0 and front[cell - 1] >= nearest:
			return true
		for k in range(start[cell], start[cell + 1]):
			var ze := ez[items[k]]
			if ze <= z and ze >= nearest and ehp[items[k]] > 0.0:
				return true
	return false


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


## Fires one volley (every shot of the unit), or nothing if the store is full and this cell has
## no bullet this step to merge into. Merging (ARCHITECTURE.md 4.9): the first merge_threshold
## shots into one (unit type, enemy column) cell each spawn a bullet, later ones add their
## damage to the cell's last bullet. Nothing is removed during WeaponSim, so that index stays valid.
static func _fire(s: SimState, type: int, x: float, z: float) -> bool:
	var cell := type * s.enemy_grid.columns + s.enemy_grid.column_of(x)
	if s.volley_stamp[cell] != s.volley_epoch:
		if s.projectiles.count >= ProjectileStore.CAPACITY:
			return false
		s.volley_stamp[cell] = s.volley_epoch
		s.volley_shots[cell] = 0
	var threshold := s.battle.merge_threshold
	var p := s.projectiles
	for k in s.unit_shots[type]:
		var fired := s.volley_shots[cell]
		s.volley_shots[cell] = fired + 1
		if fired < threshold and p.count < ProjectileStore.CAPACITY:
			s.volley_last[cell] = emit_projectile(s, type, x, z)
		else:
			var j := s.volley_last[cell]
			p.damage[j] += s.unit_damage[type] * (1.0 + s.atk_bonus)
			p.visual_count[j] += 1
	s.shots_fired += s.unit_shots[type]
	s.events.push(SimEventBuffer.Kind.SHOT_FIRED, x, z, 1.0, type)
	return true


static func emit_projectile(s: SimState, type: int, x: float, z: float) -> int:
	return s.projectiles.add(
		type,
		x,
		z,
		s.unit_projectile_speed[type],
		s.unit_projectile_radius[type],
		s.unit_damage[type] * (1.0 + s.atk_bonus),
		s.unit_range[type] * (1.0 + s.range_bonus)
	)
