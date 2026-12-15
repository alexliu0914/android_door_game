class_name WeaponSim
extends RefCounted
## Step 5: soldiers fire straight ahead (-z) whenever their cooldown is up, enemy or not
## (DECISIONS.md D19: growth gates need the bullets too). Volleys merge (ARCHITECTURE.md 4.9):
## a full ProjectileStore merges into this step's bullet of the same cell, and holds fire
## (counting the overflow) only when there is none.


static func run(s: SimState) -> void:
	s.volley_epoch += 1
	var so := s.soldiers
	var timer := so.fire_timer
	var stype := so.type_id
	var dt := SimState.DT
	var rate := ArmyOps.spd_factor(s)
	for i in so.count:
		var t := timer[i] - dt
		if t > 0.0:
			timer[i] = t
			continue
		var type := stype[i]
		var x := so.pos_x[i]
		var z := so.pos_z[i]
		if _fire(s, type, x, z):
			timer[i] = maxf(t + s.unit_cooldown[type] / rate, 0.0)
		else:
			s.projectile_overflow += 1
			timer[i] = 0.0


## Fires one volley (every shot of the unit), or nothing if the store cannot take it. Merging
## (ARCHITECTURE.md 4.9, 4.10): the first merge_threshold shots into one (unit type, pellet, enemy
## column) cell each spawn a bullet, later ones add their damage to the cell's last bullet; a
## fan's pellets have a cell each, so merged pellets keep their direction. Nothing is removed
## during WeaponSim, so a cell's last index stays valid.
static func _fire(s: SimState, type: int, x: float, z: float) -> bool:
	var columns := s.enemy_grid.columns
	var col := s.enemy_grid.column_of(x)
	var shots := s.unit_shots[type]
	var fans := s.unit_fans[type]
	var first := type * SimState.MAX_SHOTS
	var p := s.projectiles
	if not _volley_fits(s, first, shots * fans + 1 - fans, columns, col):
		return false
	var threshold := s.battle.merge_threshold
	var damage := s.unit_damage[type] * ArmyOps.atk_factor(s)
	for k in shots:
		var pellet := k * fans
		var cell := (first + pellet) * columns + col
		if s.volley_stamp[cell] != s.volley_epoch:
			s.volley_stamp[cell] = s.volley_epoch
			s.volley_shots[cell] = 0
		var fired := s.volley_shots[cell]
		s.volley_shots[cell] = fired + 1
		if fired < threshold and p.count < ProjectileStore.CAPACITY:
			s.volley_last[cell] = emit_projectile(s, type, x, z, s.unit_drift[first + pellet])
		else:
			var j := s.volley_last[cell]
			p.damage[j] += damage
			p.visual_count[j] += 1
	s.shots_fired += shots
	s.events.push(SimEventBuffer.Kind.SHOT_FIRED, x, z, 1.0, type)
	return true


## Whether a volley's `cells` pellet cells can all be served: room in the store for one new bullet
## per cell, or every cell already has a bullet this step to merge into. A volley that only part
## fits is held whole, so a fan never leaves with pellets missing.
static func _volley_fits(s: SimState, first: int, cells: int, columns: int, col: int) -> bool:
	if s.projectiles.count + cells <= ProjectileStore.CAPACITY:
		return true
	for k in cells:
		if s.volley_stamp[(first + k) * columns + col] != s.volley_epoch:
			return false
	return true


static func emit_projectile(s: SimState, type: int, x: float, z: float, drift: float = 0.0) -> int:
	return s.projectiles.add(
		type,
		x,
		z,
		s.unit_projectile_speed[type],
		s.unit_projectile_radius[type],
		s.unit_damage[type] * ArmyOps.atk_factor(s),
		s.unit_range[type] * (1.0 + s.range_bonus),
		drift,
		s.battle.weapon_look[s.weapon_tier]
	)
