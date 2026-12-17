class_name WeaponSim
extends RefCounted
## Step 5: soldiers fire straight ahead (-z) whenever their cooldown is up, enemy or not
## (DECISIONS.md D19: growth gates need the bullets too); in the boss fight each volley is turned
## towards the boss, within a limit (BossAim, P4-A3). Volleys merge (ARCHITECTURE.md 4.9):
## a full ProjectileStore merges into this step's bullet of the same cell, and holds fire
## (counting the overflow) only when there is none.

## How a shot finds its merge cell (ARCHITECTURE.md 4.16). SHOOTER: no aiming this step, the
## shooter's column (as before P4-A3). BOSS_LINE: the boss is ahead of the shooter, the column where
## the pellet crosses the boss's line, even when the aim is exactly straight (a fan's outer pellets
## still slant). AWAY: aiming is on but the boss is beside or behind the shooter, so the shot flies
## straight and away from it; these keep the shooter's column in the table's second half, so they
## never share a bullet with shots headed for the boss.
enum Key { SHOOTER, BOSS_LINE, AWAY }


static func run(s: SimState) -> void:
	s.volley_epoch += 1
	var so := s.soldiers
	var timer := so.fire_timer
	var stype := so.type_id
	var dt := SimState.DT
	var rate := ArmyOps.spd_factor(s)
	var aim_limit := BossAim.limit(s)
	for i in so.count:
		var t := timer[i] - dt
		if t > 0.0:
			timer[i] = t
			continue
		var type := stype[i]
		var x := so.pos_x[i]
		var z := so.pos_z[i]
		var aim := 0.0
		var key: int = Key.SHOOTER
		if aim_limit > 0.0:
			key = Key.BOSS_LINE if z - s.boss_z > BossAim.MIN_AHEAD else Key.AWAY
			aim = BossAim.drift(x, z, s.boss_x, s.boss_z, aim_limit)
		if _fire(s, type, x, z, aim, key):
			timer[i] = maxf(t + s.unit_cooldown[type] / rate, 0.0)
		else:
			s.projectile_overflow += 1
			timer[i] = 0.0


## Fires one volley (every shot of the unit) from (x, z) turned by `aim` (a drift, 0 straight), or
## nothing if the store cannot take it. Merging (ARCHITECTURE.md 4.9, 4.10, 4.16):
## the first merge_threshold shots into one cell (_cell) each spawn a bullet, later ones add their
## damage to the cell's last bullet; a fan's pellets have a cell each, so merged pellets keep their
## direction. Nothing is removed during WeaponSim, so a cell's last index stays valid.
static func _fire(s: SimState, type: int, x: float, z: float, aim: float, key: int) -> bool:
	var shots := s.unit_shots[type]
	var fans := s.unit_fans[type]
	var first := type * SimState.MAX_SHOTS
	var p := s.projectiles
	if not _volley_fits(s, type, shots * fans + 1 - fans, Vector2(x, z), aim, key):
		return false
	var threshold := s.battle.merge_threshold
	var damage := s.unit_damage[type] * ArmyOps.atk_factor(s)
	for k in shots:
		var pellet := k * fans
		var drift := BossAim.turn(aim, s.unit_drift[first + pellet])
		var cell := _cell(s, type, pellet, x, z, key, drift)
		if s.volley_stamp[cell] != s.volley_epoch:
			s.volley_stamp[cell] = s.volley_epoch
			s.volley_shots[cell] = 0
		var fired := s.volley_shots[cell]
		s.volley_shots[cell] = fired + 1
		if fired < threshold and p.count < ProjectileStore.CAPACITY:
			s.volley_last[cell] = emit_projectile(s, type, x, z, drift)
		else:
			var j := s.volley_last[cell]
			p.damage[j] += damage
			p.visual_count[j] += 1
	s.shots_fired += shots
	s.events.push(SimEventBuffer.Kind.SHOT_FIRED, x, z, aim, type)
	return true


## The volley table index of `pellet` of a `type` shot from (x, z) flying with `drift`:
## (half, unit type, pellet, column), the half being 1 for Key.AWAY only.
static func _cell(
	s: SimState, type: int, pellet: int, x: float, z: float, key: int, drift: float
) -> int:
	if key == Key.BOSS_LINE:
		x += drift * (z - s.boss_z)
	var row := type + (s.unit_shots.size() if key == Key.AWAY else 0)
	return (row * SimState.MAX_SHOTS + pellet) * s.enemy_grid.columns + s.enemy_grid.column_of(x)


## Whether a volley's `cells` pellet cells can all be served: room in the store for one new bullet
## per cell, or every cell already has a bullet this step to merge into. A volley that only part
## fits is held whole, so a fan never leaves with pellets missing.
## at is the shooter's (x, z); positions are float32 in the stores, so a Vector2 holds them exactly.
static func _volley_fits(
	s: SimState, type: int, cells: int, at: Vector2, aim: float, key: int
) -> bool:
	if s.projectiles.count + cells <= ProjectileStore.CAPACITY:
		return true
	var first := type * SimState.MAX_SHOTS
	for k in cells:
		var drift := BossAim.turn(aim, s.unit_drift[first + k])
		if s.volley_stamp[_cell(s, type, k, at.x, at.y, key, drift)] != s.volley_epoch:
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
