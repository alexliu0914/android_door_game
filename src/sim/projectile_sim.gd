class_name ProjectileSim
extends RefCounted
## Step 6: projectiles fly along -z. Each step's path, previous to new position, is tested
## against the enemy grid; the first living enemy on the path takes the hit (no pierce in P1).
##
## Two passes: _find_targets runs the grid query for every projectile in one inlined loop,
## because a helper call per projectile cost three times the query itself (each call re-reads a
## dozen member arrays). _resolve then applies hits in order; a target already killed earlier in
## this step is looked up again with the slow _first_hit, which is rare.
##
## Growth gates eat bullets (ARCHITECTURE.md 4.9): _find_targets also records, per projectile, the
## eating gate its path reaches (only a handful exist, so the check is an inlined loop over a
## short list that is empty most of the time). _resolve decides whether the gate or the enemy is
## met first, after any re-lookup, so an enemy killed earlier in the step cannot shield the gate.


static func run(s: SimState) -> void:
	_collect_eating_gates(s)
	_find_targets(s)
	_resolve(s)


## The growth gates that can still rise; a gate at its top level lets bullets through.
static func _collect_eating_gates(s: SimState) -> void:
	var g := s.gates
	var n := 0
	for i in g.count:
		if g.can_grow(i):
			s.eating_gates[n] = i
			n += 1
	s.eating_count = n


static func _find_targets(s: SimState) -> void:
	var p := s.projectiles
	var px := p.pos_x
	var pz := p.pos_z
	var speed := p.speed
	var travel := p.travel_left
	var radius := p.radius
	var out := s.projectile_target
	var grid := s.enemy_grid
	var start := grid.cell_start
	var items := grid.items
	var bands := grid.bands
	var last_col := grid.columns - 1
	var last_band := bands - 1
	var x0 := grid.x_min
	var z0 := grid.z_min
	var ex := s.enemies.pos_x
	var ez := s.enemies.pos_z
	var ehp := s.enemies.hp
	var etype := s.enemies.type_id
	var e_radius := s.enemy_radius
	var max_er := s.max_enemy_radius
	var dt := SimState.DT
	var gate_out := s.projectile_gate
	var eating := s.eating_gates
	var eating_n := s.eating_count
	var gx0 := s.gates.x_min
	var gx1 := s.gates.x_max
	var gz := s.gates.z
	var gate_half := s.registry.gates.row_depth * 0.5
	for i in p.count:
		var x := px[i]
		var z := pz[i]
		# The last step stops at the end of the range, so it cannot hit anything beyond it.
		var new_z := z - minf(speed[i] * dt, travel[i])
		var pr := radius[i]
		var reach := pr + max_er
		# int() truncates toward zero; only values below zero differ from floor, and the clamp
		# maps those to 0 either way.
		var c0 := clampi(int((x - reach - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		var c1 := clampi(int((x + reach - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		var b0 := clampi(int((new_z - reach - z0) / ColumnGrid.BAND_DEPTH), 0, last_band)
		var b1 := clampi(int((z + reach - z0) / ColumnGrid.BAND_DEPTH), 0, last_band)
		var target := -1
		var best := -INF
		for c in range(c0, c1 + 1):
			var base := c * bands
			for k in range(start[base + b0], start[base + b1 + 1]):
				var j := items[k]
				var ze := ez[j]
				var rr := pr + e_radius[etype[j]]
				if ze > best and ehp[j] > 0.0 and absf(ex[j] - x) <= rr:
					if ze >= new_z - rr and ze <= z + rr:
						best = ze
						target = j
		out[i] = target
		# The eating gate whose z band the path crosses and that is met first (largest z).
		var gate := -1
		var gate_entry := -INF
		for k in eating_n:
			var j := eating[k]
			if (
				x >= gx0[j]
				and x <= gx1[j]
				and z >= gz[j] - gate_half
				and new_z <= gz[j] + gate_half
			):
				var entry := minf(z, gz[j] + gate_half)
				if entry > gate_entry:
					gate_entry = entry
					gate = j
		gate_out[i] = gate


static func _resolve(s: SimState) -> void:
	var p := s.projectiles
	var px := p.pos_x
	var pz := p.pos_z
	var ppx := p.prev_x
	var ppz := p.prev_z
	var travel := p.travel_left
	var targets := s.projectile_target
	var ehp := s.enemies.hp
	var dt := SimState.DT
	var gates := s.gates
	var gate_half := s.registry.gates.row_depth * 0.5
	# Backwards, so swap-remove only moves projectiles that were already resolved.
	var i := p.count - 1
	while i >= 0:
		var x := px[i]
		var z := pz[i]
		var step := p.speed[i] * dt
		ppx[i] = x
		ppz[i] = z
		var target := targets[i]
		if target >= 0 and ehp[target] <= 0.0:
			target = _first_hit(s, x, z, z - minf(step, travel[i]), p.radius[i])
		var gate := s.projectile_gate[i]
		if gate >= 0 and gates.can_grow(gate) and _gate_first(s, gate, target, i, z, gate_half):
			GateSim.feed(s, gate, p.damage[i])
			p.remove(i)
		elif target >= 0:
			_hit(s, target, p.damage[i])
			p.remove(i)
		elif travel[i] <= step:
			p.remove(i)
		else:
			pz[i] = z - step
			travel[i] -= step
		i -= 1


## Whether projectile i, at z, meets the gate before the enemy `target` (-1 for none). The
## larger z is met first; a tie goes to the gate.
static func _gate_first(
	s: SimState, gate: int, target: int, i: int, z: float, gate_half: float
) -> bool:
	if target < 0:
		return true
	var e := s.enemies
	var enemy_entry := e.pos_z[target] + s.projectiles.radius[i] + s.enemy_radius[e.type_id[target]]
	return minf(z, s.gates.z[gate] + gate_half) >= minf(z, enemy_entry)


## Living enemy overlapping the path from z_from to z_to (z_to < z_from) nearest z_from, or -1.
static func _first_hit(s: SimState, x: float, z_from: float, z_to: float, pr: float) -> int:
	var grid := s.enemy_grid
	var e := s.enemies
	var reach := pr + s.max_enemy_radius
	var b0 := grid.band_of(z_to - reach)
	var b1 := grid.band_of(z_from + reach)
	var target := -1
	var best := -INF
	for c in range(grid.column_of(x - reach), grid.column_of(x + reach) + 1):
		var base := c * grid.bands
		for k in range(grid.cell_start[base + b0], grid.cell_start[base + b1 + 1]):
			var j := grid.items[k]
			var ze := e.pos_z[j]
			var rr := pr + s.enemy_radius[e.type_id[j]]
			if ze > best and e.hp[j] > 0.0 and absf(e.pos_x[j] - x) <= rr:
				if ze >= z_to - rr and ze <= z_from + rr:
					best = ze
					target = j
	return target


static func _hit(s: SimState, j: int, damage: float) -> void:
	var e := s.enemies
	# GAME_DESIGN.md 6: armour subtracts, but a damaging hit always deals at least 1.
	var dealt := maxf(minf(1.0, damage), damage - s.enemy_armor[e.type_id[j]])
	e.hp[j] -= dealt
	e.last_hit_step[j] = s.step_index
	s.events.push(SimEventBuffer.Kind.ENEMY_HIT, e.pos_x[j], e.pos_z[j], dealt, e.type_id[j])
