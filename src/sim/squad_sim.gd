class_name SquadSim
extends RefCounted
## Step 2: squad movement inside the lane and the automatic formation (Formation). Rebuilds the
## soldier grid for EnemySim's contact queries.


static func run(s: SimState, input: SimInput) -> void:
	if s.formation_dirty:
		Formation.relayout(s, s.soldiers.count)
	Formation.walk(s)
	var so := s.soldiers
	var n := so.count
	var off_x := so.offset_x
	var off_z := so.offset_z
	# The wider of the slots and where soldiers stand now: slots alone would let a shrinking
	# formation's outer soldiers, still walking in, past the wall; positions alone would tighten
	# the clamp step by step while a growing formation walks out.
	var extent := s.formation_extent
	var types := so.type_id
	var radius := s.unit_radius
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
