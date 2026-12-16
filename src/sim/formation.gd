class_name Formation
extends RefCounted
## Automatic formation (ARCHITECTURE.md 4.9, 4.11). relayout() hands out slots when the army
## changed: rows (P2) or a dense round formation (D23), front on z = 0 either way, row_priority
## front to back. walk() moves every soldier towards its slot at a fixed speed, so nobody teleports.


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
	var slots := _slots(s, n)
	var extent := 0.0
	for rank in n:
		var i: int = order[rank]
		var x := slots[rank].x
		var z := slots[rank].y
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


## The first n slots, front to back and left to right, front row on z = 0.
static func _slots(s: SimState, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(n)
	if s.battle.formation_shape == BattleDef.SHAPE_CIRCLE:
		var front := INF
		for k in n:
			out[k] = s.circle_slots[k]
			front = minf(front, out[k].y)
		for k in n:
			out[k].y -= front
		var sorted := Array(out)
		sorted.sort_custom(
			func(a: Vector2, b: Vector2) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x)
		)
		return PackedVector2Array(sorted)
	var columns := s.battle.columns_for(n)
	var spacing := s.battle.formation_spacing
	for rank in n:
		var row := rank / columns
		var in_row := mini(columns, n - row * columns)
		out[rank] = Vector2((rank - row * columns - (in_row - 1) * 0.5) * spacing, row * spacing)
	return out


## The `count` points of a hexagonal grid of `spacing` nearest the origin, nearest first (ties by
## z, then x, so the order is fixed). Built once per run: the slots of a round formation.
static func hex_points(spacing: float, count: int) -> PackedVector2Array:
	var reach := ceili(sqrt(float(count))) + 2
	var points := []
	var row_step := spacing * sqrt(3.0) * 0.5
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			points.append(Vector2((i + 0.5 * posmod(j, 2)) * spacing, j * row_step))
	points.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			var da := snappedf(a.length_squared(), 1e-6)
			var db := snappedf(b.length_squared(), 1e-6)
			if da != db:
				return da < db
			if a.y != b.y:
				return a.y < b.y
			return a.x < b.x
	)
	return PackedVector2Array(points.slice(0, count))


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
