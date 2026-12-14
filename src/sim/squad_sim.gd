class_name SquadSim
extends RefCounted
## Step 2: squad movement inside the lane and a fixed block formation (automatic formation is
## P2-4). Rebuilds the soldier grid for EnemySim's contact queries.


## Places n soldiers in rows of formation_columns, front row at z = 0, rows centred on the
## squad. Soldiers beyond SoldierStore.CAPACITY go to the reserve.
static func deploy(s: SimState, type: int, n: int) -> void:
	var placed := mini(n, SoldierStore.CAPACITY - s.soldiers.count)
	s.reserve += n - placed
	var columns := s.battle.formation_columns
	var spacing := s.battle.formation_spacing
	var hp := s.registry.units[type].hp
	for i in placed:
		var row := i / columns
		var in_row := mini(columns, placed - row * columns)
		var off_x := (i - row * columns - (in_row - 1) * 0.5) * spacing
		var off_z := row * spacing
		s.soldiers.add(type, s.squad_x + off_x, off_z, off_x, off_z, hp)


static func run(s: SimState, input: SimInput) -> void:
	var so := s.soldiers
	var n := so.count
	var off_x := so.offset_x
	var off_z := so.offset_z
	var types := so.type_id
	var radius := s.unit_radius
	var extent := 0.0
	for i in n:
		extent = maxf(extent, absf(off_x[i]) + radius[types[i]])
	var limit := maxf(s.half_lane() - extent, 0.0)
	s.prev_squad_x = s.squad_x
	s.squad_x = clampf(s.squad_x + input.lateral, -limit, limit)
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
