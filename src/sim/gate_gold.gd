class_name GateGold
extends RefCounted
## The gold frame of growth gates, read live (D30, ARCHITECTURE.md 4.14): a growth gate is gold
## while what it gives now beats, strictly, the best of what its row's comparable safe gates give
## now. GateStore.compare_gain stays the spawn-time base of the generator: the army grows or
## shrinks while a row scrolls in, so a frame read from spawn-time numbers would lie beside a
## multiply. Both sides go through GateRowSim.comparable_gain, the same formula the generator uses.


## 1 for each gate that is gold now, 0 for the rest.
static func beats_safe(s: SimState) -> PackedByteArray:
	var g := s.gates
	var total := ArmyOps.total_soldiers(s)
	var gains := PackedFloat32Array()
	gains.resize(g.count)
	for i in g.count:
		var value := GateSim.applied_value(s, g.effect[i], g.value(i))
		gains[i] = GateRowSim.comparable_gain(s, g.effect[i], g.unit[i], value, total)
	var out := PackedByteArray()
	out.resize(g.count)
	for i in g.count:
		if g.is_growth(i):
			var safe := _best_safe(g, gains, g.row[i])
			out[i] = 1 if not is_nan(safe) and gains[i] > safe else 0
	return out


## The best positive gain among the row's safe gates: plain gates that were never sealed (a seal
## pays nothing until broken, as in GateRowSim.row_safe_gain); NAN when none gives soldiers.
static func _best_safe(g: GateStore, gains: PackedFloat32Array, row: int) -> float:
	var best := NAN
	for j in g.count:
		if g.row[j] != row or g.is_growth(j) or g.seal_max[j] > 0.0:
			continue
		if gains[j] > 0.0 and (is_nan(best) or gains[j] > best):
			best = gains[j]
	return best
