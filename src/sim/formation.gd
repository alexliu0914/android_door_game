class_name Formation
extends RefCounted
## Automatic formation (ARCHITECTURE.md 4.9). relayout() hands out slots when the army changed;
## walk() moves every soldier towards its slot at a fixed speed, so nobody teleports.


## Assigns every soldier a slot. Rows run front to back in row_priority order; inside a
## priority, soldiers take slots in the order of where they stand now (z, then x), so a refill
## shifts only the soldiers behind it by one slot. Soldiers at index first_new or later are new:
## they queue behind their priority group's existing soldiers and appear on their slot.
static func relayout(s: SimState, first_new: int) -> void:
	var so := s.soldiers
	var n := so.count
	s.formation_dirty = false
	s.formation_extent = 0.0
	if n == 0:
		return
	var order := _slot_order(s, first_new)
	var columns := s.battle.columns_for(n)
	var spacing := s.battle.formation_spacing
	var extent := 0.0
	for rank in n:
		var i: int = order[rank]
		var row := rank / columns
		var in_row := mini(columns, n - row * columns)
		var x := (rank - row * columns - (in_row - 1) * 0.5) * spacing
		var z := row * spacing
		so.slot_x[i] = x
		so.slot_z[i] = z
		extent = maxf(extent, absf(x) + s.unit_radius[so.type_id[i]])
		if i >= first_new:
			so.offset_x[i] = x
			so.offset_z[i] = z
			so.pos_x[i] = s.squad_x + x
			so.pos_z[i] = z
			so.prev_x[i] = s.squad_x + x
			so.prev_z[i] = z
	s.formation_extent = extent


## Moves offsets one step towards the slots.
static func walk(s: SimState) -> void:
	var so := s.soldiers
	var reach := s.battle.formation_move_speed * SimState.DT
	for i in so.count:
		var dx := so.slot_x[i] - so.offset_x[i]
		var dz := so.slot_z[i] - so.offset_z[i]
		if dx == 0.0 and dz == 0.0:
			continue
		var dist := sqrt(dx * dx + dz * dz)
		if dist <= reach:
			so.offset_x[i] = so.slot_x[i]
			so.offset_z[i] = so.slot_z[i]
		else:
			so.offset_x[i] += dx / dist * reach
			so.offset_z[i] += dz / dist * reach


## Soldier indices in slot order: front to back, left to right. Allocates; only runs when the
## formation changed, never in the per-step hot loop.
static func _slot_order(s: SimState, first_new: int) -> Array:
	var so := s.soldiers
	var priority := s.unit_row_priority
	var order := range(so.count)
	order.sort_custom(
		func(a: int, b: int) -> bool:
			var pa := priority[so.type_id[a]]
			var pb := priority[so.type_id[b]]
			if pa != pb:
				return pa < pb
			if (a >= first_new) != (b >= first_new):
				return b >= first_new
			if so.offset_z[a] != so.offset_z[b]:
				return so.offset_z[a] < so.offset_z[b]
			if so.offset_x[a] != so.offset_x[b]:
				return so.offset_x[a] < so.offset_x[b]
			return a < b
	)
	return order
