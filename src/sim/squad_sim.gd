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
	var limit := lane_limit(s)
	s.prev_squad_x = s.squad_x
	s.squad_x = clampf(s.squad_x + input.lateral, -limit, limit)
	var sx := so.pos_x
	var sz := so.pos_z
	var px := so.prev_x
	var pz := so.prev_z
	var squad_x := s.squad_x
	var types := so.type_id
	var radius := s.unit_radius
	var half := s.half_lane()
	for i in n:
		px[i] = sx[i]
		pz[i] = sz[i]
		# Against the wall the outer soldiers crowd in rather than leave the lane (D23).
		var edge := half - radius[types[i]]
		sx[i] = clampf(squad_x + off_x[i], -edge, edge)
		sz[i] = off_z[i]
	s.soldier_grid.rebuild(sx, sz, n)


## How far from the middle the squad centre may go. The wider of the slots and where soldiers
## stand now counts: slots alone would let a shrinking formation's outer soldiers, still walking
## in, past the wall; positions alone would tighten the limit step by step while a growing
## formation walks out. squeeze_ratio of that half-width may be pushed against the wall.
static func lane_limit(s: SimState) -> float:
	var so := s.soldiers
	var extent := s.formation_extent
	for i in so.count:
		extent = maxf(extent, absf(so.offset_x[i]) + s.unit_radius[so.type_id[i]])
	return maxf(s.half_lane() - extent * (1.0 - s.battle.squeeze_ratio), 0.0)
