class_name ProjectileSim
extends RefCounted
## Step 6: projectiles fly along -z. Each step's path, previous to new position, is tested
## against the enemy grid; the first living enemy on the path takes the hit (no pierce in P1).
##
## A hit is tested against the enemy's whole step, prev_z to pos_z, as well as the projectile's
## (ARCHITECTURE.md 4.4): both move during the step, so a fast small enemy can pass through a
## bullet's path between the two end positions.
##
## Query passes (_sweep, _find_targets, _find_gates) run for every projectile in inlined loops,
## because a helper call per projectile cost three times the query itself (each call re-reads a
## dozen member arrays). _resolve then applies hits in order; a target already killed earlier in
## this step is looked up again with the slow _first_hit, which is rare.
##
## Some objects eat bullets (ARCHITECTURE.md 4.9, 4.10): growth gates, sealed gates, supply crates
## and the boss. _find_eaters records, per projectile, the eater its path reaches (only a handful
## exist, so the check is an inlined loop over a short list that is often empty). _resolve
## decides whether the eater or the enemy is met first, after any re-lookup, so an enemy killed
## earlier in the step cannot shield the eater.
##
## Fan pellets and aimed shots drift sideways. Gates, crates and enemies are tested at the step's
## starting x, as before P4-A3; the boss is tested against the whole slanted step
## (ARCHITECTURE.md 4.16), since aimed shots meet it at an angle and often near its edges.

enum Eater { GROWTH, SEAL, CRATE, BOSS }


static func run(s: SimState) -> void:
	_collect_eaters(s)
	_sweep(s)
	_find_targets(s)
	_find_eaters(s)
	_resolve(s)


## This step's eaters: growth gates that can still rise (one at its top lets bullets through),
## sealed gates, unbroken crates and the boss.
static func _collect_eaters(s: SimState) -> void:
	var g := s.gates
	var n := 0
	var half := s.registry.gates.row_depth * 0.5
	for i in g.count:
		var kind := Eater.SEAL if g.is_sealed(i) else (Eater.GROWTH if g.can_grow(i) else -1)
		if kind >= 0:
			_set_eater(s, n, kind, i, Vector2(g.x_min[i], g.x_max[i]), g.z[i], half)
			n += 1
	var c := s.crates
	var crate_half_z := s.registry.obstacles.depth * 0.5
	# Half a gap on each side: the gap keeps soldiers from slipping through a row, but bullets
	# lined up with it would otherwise fly past the row those soldiers are about to hit.
	var crate_pad := s.registry.obstacles.gap * 0.5
	for i in c.count:
		if c.hp[i] > 0.0:
			var half_w := c.half_width[i] + crate_pad
			var span := Vector2(c.x[i] - half_w, c.x[i] + half_w)
			_set_eater(s, n, Eater.CRATE, i, span, c.z[i], crate_half_z)
			n += 1
	if BossSim.is_target(s):
		var half_w := s.boss_def().width * 0.5
		var span := Vector2(s.boss_x - half_w, s.boss_x + half_w)
		_set_eater(s, n, Eater.BOSS, 0, span, s.boss_z, s.boss_def().depth * 0.5)
		n += 1
	s.eater_count = n


static func _set_eater(
	s: SimState, n: int, kind: int, index: int, span: Vector2, z: float, half_depth: float
) -> void:
	s.eater_kind[n] = kind
	s.eater_index[n] = index
	s.eater_x0[n] = span.x
	s.eater_x1[n] = span.y
	s.eater_front[n] = z + half_depth
	s.eater_back[n] = z - half_depth


## Pass 1: each projectile's step segment end (the last step stops at the end of its range, so
## nothing beyond it is hit) and the enemy grid cells its query covers.
static func _sweep(s: SimState) -> void:
	var p := s.projectiles
	var px := p.pos_x
	var pz := p.pos_z
	var speed := p.speed
	var travel := p.travel_left
	var radius := p.radius
	var to_z := s.projectile_to_z
	var cells := s.projectile_cells
	var grid := s.enemy_grid
	var last_col := grid.columns - 1
	var last_band := grid.bands - 1
	var x0 := grid.x_min
	var z0 := grid.z_min
	var max_er := s.max_enemy_radius
	var max_move := s.max_enemy_step
	var dt := SimState.DT
	for i in p.count:
		var x := px[i]
		var z := pz[i]
		var new_z := z - minf(speed[i] * dt, travel[i])
		to_z[i] = new_z
		var reach := radius[i] + max_er
		# int() truncates toward zero; only values below zero differ from floor, and the clamp
		# maps those to 0 either way.
		var k := i * 4
		cells[k] = clampi(int((x - reach - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		cells[k + 1] = clampi(int((x + reach - x0) / ColumnGrid.COLUMN_WIDTH), 0, last_col)
		cells[k + 2] = clampi(int((new_z - reach - z0) / ColumnGrid.BAND_DEPTH), 0, last_band)
		# An enemy whose path touched ours can end up to one step of its movement further back.
		cells[k + 3] = clampi(
			int((z + reach + max_move - z0) / ColumnGrid.BAND_DEPTH), 0, last_band
		)


## Pass 2: the living enemy each projectile's path meets first, and where it meets it.
static func _find_targets(s: SimState) -> void:
	var p := s.projectiles
	var px := p.pos_x
	var pz := p.pos_z
	var radius := p.radius
	var to_z := s.projectile_to_z
	var cells := s.projectile_cells
	var out := s.projectile_target
	var entry_out := s.projectile_entry
	var start := s.enemy_grid.cell_start
	var items := s.enemy_grid.items
	var bands := s.enemy_grid.bands
	var ex := s.enemies.pos_x
	var ez := s.enemies.pos_z
	var eprev := s.enemies.prev_z
	var ehp := s.enemies.hp
	var etype := s.enemies.type_id
	var e_radius := s.enemy_radius
	for i in p.count:
		var x := px[i]
		var z := pz[i]
		var new_z := to_z[i]
		var pr := radius[i]
		var k4 := i * 4
		var b0 := cells[k4 + 2]
		var b1 := cells[k4 + 3]
		var target := -1
		var best := -INF
		for c in range(cells[k4], cells[k4 + 1] + 1):
			var base := c * bands
			for k in range(start[base + b0], start[base + b1 + 1]):
				var j := items[k]
				var ze := ez[j]
				var rr := pr + e_radius[etype[j]]
				if (
					ze >= new_z - rr
					and eprev[j] <= z + rr
					and absf(ex[j] - x) <= rr
					and ehp[j] > 0.0
				):
					var entry := _contact_z(eprev[j], ze, z, new_z, rr)
					if entry > best:
						best = entry
						target = j
		out[i] = target
		entry_out[i] = best


## Pass 3: the eater whose range each projectile's path crosses and that is met first (largest
## z), and the z where it is met. Only a handful exist and the list is often empty.
static func _find_eaters(s: SimState) -> void:
	var p := s.projectiles
	var out := s.projectile_gate
	var out_entry := s.projectile_eater_entry
	var n := s.eater_count
	if n == 0:
		for i in p.count:
			out[i] = -1
		return
	var px := p.pos_x
	var pz := p.pos_z
	var drift := p.drift
	var to_z := s.projectile_to_z
	var kind := s.eater_kind
	var x0 := s.eater_x0
	var x1 := s.eater_x1
	var front := s.eater_front
	var back := s.eater_back
	for i in p.count:
		var x := px[i]
		var z := pz[i]
		var new_z := to_z[i]
		var d := drift[i]
		var found := -1
		var found_entry := -INF
		for k in n:
			if d != 0.0 and kind[k] == Eater.BOSS:
				var slanted := _slanted_entry(
					x, z, new_z, d, Vector4(x0[k], x1[k], back[k], front[k])
				)
				if slanted > found_entry:
					found_entry = slanted
					found = k
			elif x >= x0[k] and x <= x1[k] and z >= back[k] and new_z <= front[k]:
				var entry := minf(z, front[k])
				if entry > found_entry:
					found_entry = entry
					found = k
		out[i] = found
		out_entry[i] = found_entry


## Where a path from (x, z) to z_to, drifting d sideways per metre, first enters the rectangle
## box (x from .x to .y, z from .z to .w): the largest z of the path inside it, or -INF.
static func _slanted_entry(x: float, z: float, z_to: float, d: float, box: Vector4) -> float:
	var lo := maxf(z_to, box.z)
	var hi := minf(z, box.w)
	# x at z' is x + d * (z - z'); solve box.x <= it <= box.y for z'.
	var a := z - (box.x - x) / d
	var b := z - (box.y - x) / d
	lo = maxf(lo, minf(a, b))
	hi = minf(hi, maxf(a, b))
	return hi if lo <= hi else -INF


static func _resolve(s: SimState) -> void:
	var p := s.projectiles
	var px := p.pos_x
	var pz := p.pos_z
	var ppx := p.prev_x
	var ppz := p.prev_z
	var travel := p.travel_left
	var drift := p.drift
	var targets := s.projectile_target
	var ehp := s.enemies.hp
	var dt := SimState.DT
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
			target = _first_hit(s, i, x, z, z - minf(step, travel[i]), p.radius[i])
		var eater := s.projectile_gate[i]
		if eater >= 0 and _eater_alive(s, eater) and _eater_first(target, i, s):
			var at := s.projectile_eater_entry[i]
			var hit_x := x if s.eater_kind[eater] != Eater.BOSS else x + drift[i] * (z - at)
			_feed(s, eater, p.damage[i], hit_x, at)
			p.remove(i)
		elif target >= 0:
			_hit(s, target, p.damage[i])
			p.remove(i)
		elif travel[i] <= step:
			p.remove(i)
		else:
			pz[i] = z - step
			# A fan pellet drifts sideways; this step's hit test used its x at the step's start.
			px[i] = x + drift[i] * step
			travel[i] -= step
		i -= 1


## Whether projectile i meets its eater before the enemy `target` (-1 for none). The larger z is
## met first; a tie goes to the eater.
static func _eater_first(target: int, i: int, s: SimState) -> bool:
	if target < 0:
		return true
	return s.projectile_eater_entry[i] >= s.projectile_entry[i]


## An eater fed earlier this step may be full (growth gate at its top) or broken by now.
static func _eater_alive(s: SimState, k: int) -> bool:
	var index := s.eater_index[k]
	match s.eater_kind[k]:
		Eater.GROWTH:
			return s.gates.can_grow(index)
		Eater.SEAL:
			return s.gates.is_sealed(index)
		Eater.CRATE:
			return s.crates.hp[index] > 0.0
		_:
			return BossSim.is_target(s)


static func _feed(s: SimState, k: int, damage: float, x: float, z: float) -> void:
	var index := s.eater_index[k]
	match s.eater_kind[k]:
		Eater.GROWTH:
			GateSim.feed(s, index, damage)
		Eater.SEAL:
			GateSim.damage_seal(s, index, damage, x, z)
		Eater.CRATE:
			CrateSim.damage(s, index, damage, x, z)
		_:
			BossSim.damage(s, damage, x, z)


## The z a projectile moving from z_from to z_to (z_to <= z_from) has reached when it first
## touches an enemy whose centre moved from e_prev to e_now during the same step, within reach
## rr. Only call it for an enemy that does touch (e_prev <= z_from + rr and e_now >= z_to - rr).
## The gap e - p grows linearly from e_prev - z_from to e_now - z_to; contact starts where it
## reaches -rr, or at once if it started past that.
static func _contact_z(e_prev: float, e_now: float, z_from: float, z_to: float, rr: float) -> float:
	var gap := e_prev - z_from
	if gap >= -rr:
		return z_from
	var travel := z_from - z_to
	return z_from - travel * (-rr - gap) / (e_now - e_prev + travel)


## Living enemy whose step touches projectile i's path from z_from to z_to (z_to < z_from) and
## that it meets first, or -1. Also records where in projectile_entry.
static func _first_hit(s: SimState, i: int, x: float, z_from: float, z_to: float, pr: float) -> int:
	var grid := s.enemy_grid
	var e := s.enemies
	var reach := pr + s.max_enemy_radius
	var b0 := grid.band_of(z_to - reach)
	var b1 := grid.band_of(z_from + reach + s.max_enemy_step)
	var target := -1
	var best := -INF
	for c in range(grid.column_of(x - reach), grid.column_of(x + reach) + 1):
		var base := c * grid.bands
		for k in range(grid.cell_start[base + b0], grid.cell_start[base + b1 + 1]):
			var j := grid.items[k]
			var ze := e.pos_z[j]
			var rr := pr + s.enemy_radius[e.type_id[j]]
			if ze >= z_to - rr and e.prev_z[j] <= z_from + rr and e.hp[j] > 0.0:
				if absf(e.pos_x[j] - x) <= rr:
					var entry := _contact_z(e.prev_z[j], ze, z_from, z_to, rr)
					if entry > best:
						best = entry
						target = j
	s.projectile_entry[i] = best
	return target


static func _hit(s: SimState, j: int, damage: float) -> void:
	var e := s.enemies
	# GAME_DESIGN.md 6: armour subtracts, but a damaging hit always deals at least 1.
	var dealt := maxf(minf(1.0, damage), damage - s.enemy_armor[e.type_id[j]])
	e.hp[j] -= dealt
	e.last_hit_step[j] = s.step_index
	s.events.push(SimEventBuffer.Kind.ENEMY_HIT, e.pos_x[j], e.pos_z[j], dealt, e.type_id[j])
