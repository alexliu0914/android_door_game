class_name GateSim
extends RefCounted
## Step 7: gates scroll towards the squad; a row that reaches the squad's front (z >= 0) gives
## the squad one gate, whose current ladder value is applied through ArmyOps (ARCHITECTURE.md
## 4.9). Also holds feed(), the growth gates' side of ProjectileSim.

## Squad overlaps closer than this count as equal, so float noise cannot decide a tie.
const OVERLAP_EPSILON := 1e-5


static func run(s: SimState) -> void:
	var g := s.gates
	var dz := s.scroll_speed * SimState.DT
	for i in g.count:
		g.prev_z[i] = g.z[i]
		g.z[i] += dz
	var i := _first_arrived(g)
	while i >= 0:
		_pass_row(s, g.row[i])
		i = _first_arrived(g)


## A growth gate takes `damage` of bullet damage and rises a level per its level_hp; a big merged
## volley can raise several levels at once, with one GATE_GREW for the whole feed. At the top
## level the gate takes no more.
static func feed(s: SimState, i: int, damage: float) -> void:
	var g := s.gates
	var level_hp := g.level_hp[i]
	var before := g.level[i]
	g.damage[i] += damage
	while g.can_grow(i) and g.damage[i] >= level_hp:
		g.damage[i] -= level_hp
		g.level[i] += 1
	if g.level[i] != before:
		s.events.push(SimEventBuffer.Kind.GATE_GREW, _centre(g, i), g.z[i], g.value(i), g.effect[i])
	if not g.can_grow(i):
		g.damage[i] = 0.0


## A sealed gate takes bullet damage; at 0 it breaks and from then on is an ordinary gate.
static func damage_seal(s: SimState, i: int, amount: float, x: float, z: float) -> void:
	var g := s.gates
	g.seal_hp[i] = maxf(g.seal_hp[i] - amount, 0.0)
	s.events.push(SimEventBuffer.Kind.OBJECT_HIT, x, z, amount, -1)
	if g.seal_hp[i] <= 0.0:
		s.events.push(
			SimEventBuffer.Kind.SEAL_BROKEN, _centre(g, i), g.z[i], g.value(i), g.effect[i]
		)


static func _first_arrived(g: GateStore) -> int:
	for i in g.count:
		if g.z[i] >= 0.0:
			return i
	return -1


## The squad takes the gate of `row` it overlaps most; the whole row then disappears.
static func _pass_row(s: SimState, row: int) -> void:
	var g := s.gates
	_apply(s, pick(s, row))
	var i := g.count - 1
	# Descending, so a swap-remove never moves a gate that is still to be checked.
	while i >= 0:
		if g.row[i] == row:
			g.remove(i)
		i -= 1


## Index of the gate of `row` the squad would take where it stands now.
static func pick(s: SimState, row: int) -> int:
	var narrowest := INF
	for i in s.gates.count:
		if s.gates.row[i] == row:
			narrowest = minf(narrowest, s.gates.x_max[i] - s.gates.x_min[i])
	# The generator keeps rows to gates the squad can choose between (GateRowSim.reachable_gates),
	# but the army can outgrow that while the row is on its way. Once the formation is at least as
	# wide as a gate, the outer gates can never win on overlap, so the squad's place within its
	# reach stands for a place on the lane instead: fully left takes the leftmost gate.
	if s.formation_extent >= narrowest:
		return _pick_by_reach(s, row)
	return _pick_by_overlap(s, row)


static func _pick_by_reach(s: SimState, row: int) -> int:
	var g := s.gates
	var half := s.half_lane()
	var reach := SquadSim.lane_limit(s)
	var x := 0.0 if reach <= 0.0 else clampf(s.squad_x / reach, -1.0, 1.0) * half
	# The gate under x: the one starting furthest right but not right of x. The leftmost gate starts
	# at the lane's edge, so there always is one.
	var chosen := -1
	for i in g.count:
		if g.row[i] == row and g.x_min[i] <= x and (chosen < 0 or g.x_min[i] > g.x_min[chosen]):
			chosen = i
	return chosen


static func _pick_by_overlap(s: SimState, row: int) -> int:
	var g := s.gates
	# Squeezed against a wall the formation ends at the lane edge (D23).
	var lo := maxf(s.squad_x - s.formation_extent, -s.half_lane())
	var hi := minf(s.squad_x + s.formation_extent, s.half_lane())
	var chosen := -1
	var best_overlap := -1.0
	for i in g.count:
		if g.row[i] != row:
			continue
		var overlap := maxf(minf(hi, g.x_max[i]) - maxf(lo, g.x_min[i]), 0.0)
		if chosen < 0 or _beats(g, s.squad_x, i, overlap, chosen, best_overlap):
			chosen = i
			best_overlap = overlap
	return chosen


## More overlap wins; on a tie the gate that contains the squad centre, then the one further
## left (the lower index within its row; slots are reshuffled by removals, x is not).
static func _beats(
	g: GateStore, squad_x: float, i: int, overlap: float, best: int, best_overlap: float
) -> bool:
	if absf(overlap - best_overlap) > OVERLAP_EPSILON:
		return overlap > best_overlap
	var i_has := g.x_min[i] <= squad_x and squad_x <= g.x_max[i]
	var best_has := g.x_min[best] <= squad_x and squad_x <= g.x_max[best]
	if i_has != best_has:
		return i_has
	return g.x_min[i] < g.x_min[best]


static func _apply(s: SimState, i: int) -> void:
	var g := s.gates
	if g.is_sealed(i):
		s.events.push(
			SimEventBuffer.Kind.GATE_SEALED_PASSED, _centre(g, i), g.z[i], g.value(i), g.effect[i]
		)
		return
	var value := applied_value(s, g.effect[i], g.value(i))
	match g.effect[i]:
		GateEffect.Kind.COUNT:
			if value > 0.0:
				ArmyOps.add_soldiers(s, s.battle.squad_unit, roundi(value))
			elif value < 0.0:
				ArmyOps.remove_soldiers(s, roundi(-value))
		GateEffect.Kind.UNIT:
			ArmyOps.add_soldiers(s, g.unit[i], roundi(value))
		GateEffect.Kind.DIVIDE:
			if value < 0.0:
				ArmyOps.divide(s, 1 - roundi(value))
			else:
				ArmyOps.add_soldiers(s, s.battle.squad_unit, roundi(value))
		GateEffect.Kind.MULTIPLY:
			ArmyOps.multiply(s, value)
		var kind:
			ArmyOps.add_bonus(s, kind as GateEffect.Kind, value)
	s.events.push(SimEventBuffer.Kind.GATE_PASSED, _centre(g, i), g.z[i], value, g.effect[i])


## The value a gate of `kind` storing `raw` applies, which its label must promise too: the float32
## ladder stores x1.3 as 1.2999999523, and 30 soldiers x that floors to 38, so fractional values
## are snapped back to their step; whole-soldier effects are rounded to the nearest soldier.
static func applied_value(s: SimState, kind: int, raw: float) -> float:
	if kind in [GateEffect.Kind.COUNT, GateEffect.Kind.UNIT, GateEffect.Kind.DIVIDE]:
		return roundf(raw)
	return snappedf(raw, s.registry.gates.effect_round[kind])


static func _centre(g: GateStore, i: int) -> float:
	return (g.x_min[i] + g.x_max[i]) * 0.5
