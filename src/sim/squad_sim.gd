class_name SquadSim
extends RefCounted
## Step 2: squad movement inside the lane and the automatic formation (Formation). Rebuilds the
## soldier grid for EnemySim's contact queries.


## Puts n soldiers on the field (the rest wait in the reserve) and lays out the formation.
static func deploy(s: SimState, type: int, n: int) -> void:
	var placed := mini(n, SoldierStore.CAPACITY - s.soldiers.count)
	s.reserve += n - placed
	var first_new := s.soldiers.count
	var hp := s.registry.units[type].hp
	for i in placed:
		s.soldiers.add(type, s.squad_x, 0.0, 0.0, 0.0, hp)
	Formation.relayout(s, first_new)


static func run(s: SimState, input: SimInput) -> void:
	if s.formation_dirty:
		Formation.relayout(s, s.soldiers.count)
	Formation.walk(s)
	var so := s.soldiers
	var n := so.count
	var limit := maxf(s.half_lane() - s.formation_extent, 0.0)
	s.prev_squad_x = s.squad_x
	s.squad_x = clampf(s.squad_x + input.lateral, -limit, limit)
	var off_x := so.offset_x
	var off_z := so.offset_z
	var sx := so.pos_x
	var sz := so.pos_z
	var px := so.prev_x
	var pz := so.prev_z
	var squad_x := s.squad_x
	for i in n:
		px[i] = sx[i]
		pz[i] = sz[i]
		sx[i] = squad_x + off_x[i]
		sz[i] = off_z[i]
	s.soldier_grid.rebuild(sx, sz, n)
