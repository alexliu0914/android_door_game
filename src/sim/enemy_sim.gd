class_name EnemySim
extends RefCounted
## Step 3: enemies advance at speed + scroll, stop at the first soldier they touch and hit it,
## and leave once past despawn_z. Rebuilds the enemy grid for WeaponSim and ProjectileSim.
## Contact queries run in one inlined pass for speed (see ProjectileSim); soldiers do not move
## during this step, so finding every contact before applying any is exact. The query also
## covers the step's movement: an enemy that would jump over a soldier's whole contact window
## (fast and small) stops inside it instead.


static func run(s: SimState) -> void:
	_find_contacts(s)
	_advance(s)
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)


static func _find_contacts(s: SimState) -> void:
	var e := s.enemies
	var ex := e.pos_x
	var ez := e.pos_z
	var etype := e.type_id
	var e_radius := s.enemy_radius
	var e_speed := s.enemy_speed
	var scroll := s.battle.scroll_speed
	var out := s.enemy_target
	var stop_out := s.enemy_stop_z
	var grid := s.soldier_grid
	var start := grid.cell_start
	var items := grid.items
	var bands := grid.bands
	var last_col := grid.columns - 1
	var last_band := bands - 1
	var x0 := grid.x_min
	var z0 := grid.z_min
	var sx := s.soldiers.pos_x
	var sz := s.soldiers.pos_z
	var stype := s.soldiers.type_id
	var u_radius := s.unit_radius
	var reach := s.battle.melee_reach
	var max_sr := s.max_unit_radius
	for i in e.count:
		var x := ex[i]
		var z := ez[i]
		var er := e_radius[etype[i]]
		var move := (e_speed[etype[i]] + scroll) * SimState.DT
		var touch := er + max_sr
		var c0 := clampi(int((x - touch - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		var c1 := clampi(int((x + touch - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		var b0 := clampi(int((z - touch - z0) / ColumnGrid.BAND_DEPTH), 0, last_band)
		var b1 := clampi(int((z + touch + reach + move - z0) / ColumnGrid.BAND_DEPTH), 0, last_band)
		var target := -1
		var best := INF
		var stop := INF
		for c in range(c0, c1 + 1):
			var base := c * bands
			for k in range(start[base + b0], start[base + b1 + 1]):
				var j := items[k]
				var rr := er + u_radius[stype[j]]
				var dz := sz[j] - z
				if absf(sx[j] - x) > rr:
					continue
				if dz >= -rr and dz <= rr + reach:
					if dz < best:
						best = dz
						target = j
				elif dz > rr + reach and dz - move < -rr:
					# The window's middle, not its front edge: the edge does not survive the float32
					# store exactly, and an enemy parked just outside it would never fight.
					stop = minf(stop, sz[j] - 0.5 * reach)
		out[i] = target
		stop_out[i] = stop


static func _advance(s: SimState) -> void:
	var e := s.enemies
	var ez := e.pos_z
	var etype := e.type_id
	var estate := e.state
	var targets := s.enemy_target
	var stops := s.enemy_stop_z
	var e_speed := s.enemy_speed
	var e_dps := s.enemy_melee_dps
	var shp := s.soldiers.hp
	var scroll := s.battle.scroll_speed
	var despawn := s.battle.despawn_z
	var dt := SimState.DT
	var deal_damage := not s.invincible
	# Backwards, so swap-remove only moves enemies that were already handled.
	var i := e.count - 1
	while i >= 0:
		var type := etype[i]
		var z := ez[i]
		e.prev_x[i] = e.pos_x[i]
		e.prev_z[i] = z
		var target := targets[i]
		if target >= 0:
			estate[i] = EnemyStore.State.MELEE
			if deal_damage:
				shp[target] -= e_dps[type] * dt
		else:
			estate[i] = EnemyStore.State.ADVANCING
			z = minf(z + (e_speed[type] + scroll) * dt, stops[i])
			ez[i] = z
			if z > despawn:
				e.remove(i)
				s.enemies_escaped += 1
		i -= 1
