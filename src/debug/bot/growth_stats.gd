class_name GrowthStats
extends RefCounted
## How a bot's army grew (P4-A1.5, TEST_PLAN.md section 4): the army at fixed times, when it first
## reached a size, where its soldiers came from, and every growth gate from the moment it appeared
## to its fate (shot at, chosen, turned positive, filled), with the share of its shooting window
## each step took. Reads only SimWorld's public readouts and events.

const TIMES: PackedInt32Array = [5, 10, 15, 20, 25, 30, 35, 40]
const MILESTONES: PackedInt32Array = [100, 200, 300, 500, 1000]
const K := SimEventBuffer.Kind

var _range: float
var _samples := {}
var _firsts := {}
var _boss := {}
var _sources := {}
## Per gate key "row:x0": what it was when it appeared and when its milestones came.
var _gates := {}
var _before := 0
var _pre_row := PackedInt32Array()
var _pre_x0 := PackedFloat32Array()
var _pre_x1 := PackedFloat32Array()
var _pre_z := PackedFloat32Array()


func _init(registry: DataRegistry) -> void:
	_range = registry.units[registry.battle.squad_unit].attack_range


## Soldiers a gate gives an army of `total` (NAN for bonuses, which are not soldiers).
static func gain_of(effect: int, value: float, total: int) -> float:
	match effect:
		GateEffect.Kind.COUNT, GateEffect.Kind.UNIT:
			return value
		GateEffect.Kind.MULTIPLY:
			return floorf(total * value + 1e-6) - total
		GateEffect.Kind.DIVIDE:
			if value < 0.0:
				return -(total - maxf(1.0, ceilf(total / (1.0 - roundf(value)))))
			return value
	return NAN


func before_step(world: SimWorld) -> void:
	_before = world.soldier_total
	_pre_row = world.gate_row
	_pre_x0 = world.gate_x_min
	_pre_x1 = world.gate_x_max
	_pre_z = world.gate_z
	var values := world.gate_value
	var effects := world.gate_effect
	var levels := world.gate_levels
	var level := world.gate_level
	var progress := world.gate_progress
	var reach := _range * (1.0 + world.range_bonus)
	for i in _pre_row.size():
		var key := _key(_pre_row[i], _pre_x0[i])
		if not _gates.has(key):
			_gates[key] = _new_gate(world, i, values[i])
			if levels[i] > 1:
				# Top against the row's best plain gate, both as soldiers when the gate appeared.
				var top := gain_of(effects[i], world.gate_top_value[i], _before)
				_gates[key]["safe"] = _best_safe(i, values, effects, levels)
				_gates[key]["top_gain"] = top
		var g: Dictionary = _gates[key]
		g["shot"] = g["shot"] or level[i] > 0 or progress[i] > 0.0
		if _pre_z[i] > -reach and g["range_step"] < 0:
			g["range_step"] = world.step_index
		if levels[i] <= 1 or g["range_step"] < 0:
			continue
		_note(g, "pos_step", values[i] > 0.0, world)
		_note(g, "top_step", level[i] >= levels[i] - 1, world)
		var gain := gain_of(effects[i], values[i], _before)
		var safe := _best_safe(i, values, effects, levels)
		_note(g, "beat_step", not is_nan(gain) and not is_nan(safe) and gain > safe, world)


func _new_gate(world: SimWorld, i: int, value: float) -> Dictionary:
	return {
		"effect": world.gate_effect[i],
		"growth": world.gate_levels[i] > 1,
		"start": value,
		"top": world.gate_top_value[i],
		"total": _before,
		"step": world.step_index,
		"range_step": -1,
		"shot": false,
		"chosen": false,
	}


static func _note(g: Dictionary, name: String, reached: bool, world: SimWorld) -> void:
	if reached and not g.has(name):
		g[name] = world.step_index


## The best soldier gain among the row's plain gates, NAN when none is in soldiers.
func _best_safe(
	i: int, values: PackedFloat32Array, effects: PackedInt32Array, levels: PackedInt32Array
) -> float:
	var best := NAN
	for j in _pre_row.size():
		if _pre_row[j] != _pre_row[i] or levels[j] > 1:
			continue
		var gain := gain_of(effects[j], values[j], _before)
		if not is_nan(gain) and (is_nan(best) or gain > best):
			best = gain
	return best


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	var killed := 0
	var crate := 0.0
	var passed := -1
	for e in events.count:
		match events.kind[e]:
			K.SOLDIER_KILLED:
				killed += 1
			K.CRATE_BROKEN:
				if events.ival[e] == CrateReward.Kind.COUNT:
					crate += events.value[e]
			K.GATE_PASSED:
				passed = e
	var gain := world.soldier_total - _before + killed
	if passed >= 0:
		_on_passed(world, events, passed, gain - crate)
	if crate > 0.0:
		_add_source("crate", crate)
	_add_source("lost", killed)
	_sample(world)


func _on_passed(world: SimWorld, events: SimEventBuffer, e: int, gain: float) -> void:
	var gi := -1
	for j in _pre_row.size():
		var centre := (_pre_x0[j] + _pre_x1[j]) * 0.5
		if absf(centre - events.x[e]) <= 1e-3 and (gi < 0 or _pre_z[j] > _pre_z[gi]):
			gi = j
	var growth := false
	if gi >= 0:
		var g: Dictionary = _gates[_key(_pre_row[gi], _pre_x0[gi])]
		g["chosen"] = true
		g["pass_step"] = world.step_index
		g["pass_value"] = events.value[e]
		g["pass_gain"] = gain
		growth = g["growth"]
		_close_row(_pre_row[gi], world.step_index)
	var name: String = GateEffect.Kind.keys()[events.ival[e]] + ("_growth" if growth else "")
	_add_source("gate_" + name.to_lower(), gain)


## Every gate of a passed row is done: its window ends now.
func _close_row(row: int, step: int) -> void:
	for j in _pre_row.size():
		if _pre_row[j] == row:
			var g: Dictionary = _gates[_key(row, _pre_x0[j])]
			g["end_step"] = step


func _add_source(name: String, amount: float) -> void:
	_sources[name] = float(_sources.get(name, 0.0)) + amount


func _sample(world: SimWorld) -> void:
	for t in TIMES:
		if world.step_index == roundi(t / SimWorld.DT):
			_samples[str(t)] = [world.soldier_count, world.reserve_count]
	for n in MILESTONES:
		if not _firsts.has(str(n)) and world.soldier_total >= n:
			_firsts[str(n)] = snappedf(world.step_index * SimWorld.DT, 0.01)
	if _boss.is_empty() and world.level.boss_started:
		_boss = {"field": world.soldier_count, "reserve": world.reserve_count}


static func _key(row: int, x0: float) -> String:
	return "%d:%.2f" % [row, x0]


func add_to(result: Dictionary) -> void:
	result["army_at"] = _samples
	result["army_first"] = _firsts
	result["army_boss"] = _boss
	result["sources"] = _sources
	var gates := []
	for key: String in _gates:
		var g: Dictionary = _gates[key]
		if g["growth"] and g.has("end_step"):
			gates.append(_gate_record(g))
	result["growth_gates"] = gates


## One growth gate's fate; *_share is where in its shooting window (entering range to the pass) a
## milestone came, missing when it never did.
static func _gate_record(g: Dictionary) -> Dictionary:
	var r := {
		"effect": GateEffect.Kind.keys()[g["effect"]],
		"start": g["start"],
		"top": g["top"],
		"total": g["total"],
		"shot": g["shot"],
		"chosen": g["chosen"],
		"safe": g.get("safe", NAN),
		"top_gain": g.get("top_gain", NAN),
	}
	if g["chosen"]:
		r["value"] = g["pass_value"]
		r["gain"] = g["pass_gain"]
	var r0: int = g["range_step"]
	if r0 < 0:
		return r
	var window := maxf((g["end_step"] - r0) * SimWorld.DT, SimWorld.DT)
	r["window"] = snappedf(window, 0.01)
	for name in ["pos", "beat", "top"]:
		if g.has(name + "_step"):
			r[name + "_share"] = snappedf((g[name + "_step"] - r0) * SimWorld.DT / window, 0.001)
	return r
