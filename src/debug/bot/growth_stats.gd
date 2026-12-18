class_name GrowthStats
extends RefCounted
## How a bot's army grew (P4-A1.5, TEST_PLAN.md section 4): the army at fixed times, when it first
## reached a size, where its soldiers came from, and every growth gate from the moment it appeared
## to its fate (shot at, chosen, turned positive, filled), with the share of its shooting window
## each step took. Reads only SimWorld's public readouts and events.

const TIMES: PackedInt32Array = [5, 10, 15, 20, 25, 30, 35, 40]
const MILESTONES: PackedInt32Array = [100, 200, 300, 500, 1000]
const K := SimEventBuffer.Kind
## Row tags of plain gates besides soldier gates (_tag).
const TAGS := {
	GateEffect.Kind.MULTIPLY: "multiply",
	GateEffect.Kind.UNIT: "unit",
	GateEffect.Kind.DIVIDE: "divide",
}

var _range: float
var _samples := {}
var _firsts := {}
var _boss := {}
var _sources := {}
## Per gate key "row:x0": what it was when it appeared and when its milestones came.
var _gates := {}
var _before := 0
var _boss_closed := false
var _pre_row := PackedInt32Array()
var _pre_x0 := PackedFloat32Array()
var _pre_x1 := PackedFloat32Array()
var _pre_z := PackedFloat32Array()
var _pre_unit := PackedInt32Array()
var _pre_seal := PackedFloat32Array()
## Basic soldiers one unit of each type is worth (units.json power_cost), as the generator counts.
var _unit_cost := PackedFloat32Array()


func _init(registry: DataRegistry) -> void:
	_range = registry.units[registry.battle.squad_unit].attack_range
	for unit in registry.units:
		_unit_cost.append(unit.power_cost)


## Soldiers a gate gives an army of `total` (NAN for bonuses, which are not soldiers).
static func gain_of(effect: int, value: float, total: int) -> float:
	match effect:
		GateEffect.Kind.COUNT, GateEffect.Kind.UNIT:
			return value
		GateEffect.Kind.MULTIPLY:
			return ArmyOps.multiply_gain(total, value)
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
	_pre_unit = world.gate_unit
	_pre_seal = world.gate_seal_hp
	var values := world.gate_value
	var effects := world.gate_effect
	var levels := world.gate_levels
	var level := world.gate_level
	var progress := world.gate_progress
	var reach := _range * (1.0 + world.range_bonus)
	var live := world.gate_beats_safe
	var gains := world.gate_gain
	var compare := world.gate_compare_gain
	for i in _pre_row.size():
		var key := _key(_pre_row[i], _pre_x0[i])
		if not _gates.has(key):
			_gates[key] = _new_gate(world, i, values[i])
			if levels[i] > 1:
				_note_row(world, i, _gates[key])
		var g: Dictionary = _gates[key]
		g["shot"] = g["shot"] or level[i] > 0 or progress[i] > 0.0
		if _pre_z[i] > -reach and g["range_step"] < 0:
			g["range_step"] = world.step_index
		if levels[i] > 1:
			_note_gold(g, live[i] == 1, gains[i] > compare[i], gains[i])
		if levels[i] <= 1 or g["range_step"] < 0:
			continue
		_note(g, "pos_step", values[i] > 0.0, world)
		_note(g, "top_step", level[i] >= levels[i] - 1, world)
		var gain := gain_of(effects[i], values[i], _before)
		var safe := _best_safe(i, values, effects, levels)
		_note(g, "beat_step", not is_nan(gain) and not is_nan(safe) and gain > safe, world)


## The gold frame this step by the live rule (D30) and by the spawn-time rule it replaced, with
## frame counts: the last step before the pass is what the player chose by.
static func _note_gold(g: Dictionary, live: bool, spawn: bool, gain: float) -> void:
	var f: PackedInt32Array = g.get("frames", PackedInt32Array([0, 0, 0, 0]))
	f[0] += 1
	f[1] += int(live)
	f[2] += int(spawn)
	f[3] += int(live != spawn)
	g["frames"] = f
	g["gold_live"] = live
	g["gold_spawn"] = spawn
	g["gain_last"] = gain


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


## A new growth gate's row as the player sees it when it appears: what stands beside it (plain
## soldier gates, sealed gates, another growth gate, a unit gate, bonuses), the best plain soldier
## gain there, its own top as soldiers, and the generator's own comparison (gate_compare_gain).
func _note_row(world: SimWorld, i: int, g: Dictionary) -> void:
	var values := world.gate_value
	var effects := world.gate_effect
	var levels := world.gate_levels
	var seals := world.gate_seal_hp
	var tags := PackedStringArray()
	for j in _pre_row.size():
		if _pre_row[j] == _pre_row[i] and j != i:
			tags.append(_tag(effects[j], values[j], levels[j] > 1, seals[j] > 0.0))
	tags.sort()
	g["row"] = "+".join(tags)
	g["safe"] = _best_safe(i, values, effects, levels)
	g["top_gain"] = gain_of(effects[i], world.gate_top_value[i], _before)
	g["cmp_sim"] = world.gate_compare_gain[i]
	g["max_sim"] = world.gate_max_gain[i]


static func _tag(effect: int, value: float, growth: bool, sealed: bool) -> String:
	if growth:
		return "growth"
	if sealed:
		return "sealed"
	if effect == GateEffect.Kind.COUNT:
		return "count" if value > 0.0 else "negative"
	return TAGS.get(effect, "bonus")


static func _note(g: Dictionary, name: String, reached: bool, world: SimWorld) -> void:
	if reached and not g.has(name):
		g[name] = world.step_index


## The best soldier gain among the row's plain gates, NAN when none is in soldiers: the same
## comparison as the generator's gold frame (GateRowSim.row_safe_gain), so unit gates count in
## basic soldiers by power cost and sealed gates, which pay nothing until broken, do not count.
func _best_safe(
	i: int, values: PackedFloat32Array, effects: PackedInt32Array, levels: PackedInt32Array
) -> float:
	var best := NAN
	for j in _pre_row.size():
		if _pre_row[j] != _pre_row[i] or levels[j] > 1 or _pre_seal[j] > 0.0:
			continue
		var gain := gain_of(effects[j], values[j], _before)
		if effects[j] == GateEffect.Kind.UNIT and _pre_unit[j] >= 0:
			gain *= _unit_cost[_pre_unit[j]]
		if not is_nan(gain) and (is_nan(best) or gain > best):
			best = gain
	return best


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	var killed := 0
	var crate := 0.0
	var passed := -1
	var sealed_passed := -1
	for e in events.count:
		match events.kind[e]:
			K.SOLDIER_KILLED:
				killed += 1
			K.CRATE_BROKEN:
				if events.ival[e] == CrateReward.Kind.COUNT:
					crate += events.value[e]
			K.GATE_PASSED:
				passed = e
			K.GATE_SEALED_PASSED:
				sealed_passed = e
	var gain := world.soldier_total - _before + killed
	if passed >= 0:
		_on_passed(world, events, passed, gain - crate)
	if sealed_passed >= 0:
		_on_sealed_passed(world, events.x[sealed_passed])
	_close_cleared_rows(world)
	if crate > 0.0:
		_add_source("crate", crate)
	_add_source("lost", killed)
	_sample(world)


func _on_passed(world: SimWorld, events: SimEventBuffer, e: int, gain: float) -> void:
	var gi := _passed_gate(events.x[e])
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


## The squad ran through a sealed gate it had not broken (PR #6 review): the row is done like any
## passed row, the sealed gate counts as the choice, and nothing is paid.
func _on_sealed_passed(world: SimWorld, centre: float) -> void:
	var gi := _passed_gate(centre)
	if gi < 0:
		return
	var g: Dictionary = _gates[_key(_pre_row[gi], _pre_x0[gi])]
	g["chosen"] = true
	g["sealed_unbroken"] = true
	g["pass_step"] = world.step_index
	_close_row(_pre_row[gi], world.step_index)


## The boss clears the lane: rows still on their way are done, passed by nobody.
func _close_cleared_rows(world: SimWorld) -> void:
	if _boss_closed or not world.level.boss_started:
		return
	_boss_closed = true
	for key: String in _gates:
		var g: Dictionary = _gates[key]
		if not g.has("end_step"):
			g["end_step"] = world.step_index
			g["cleared"] = true


## The gate of the row being passed at `centre`: rows in flight reuse the same centres, so the
## one nearest the squad (largest z).
func _passed_gate(centre: float) -> int:
	var gi := -1
	for j in _pre_row.size():
		var c := (_pre_x0[j] + _pre_x1[j]) * 0.5
		if absf(c - centre) <= 1e-3 and (gi < 0 or _pre_z[j] > _pre_z[gi]):
			gi = j
	return gi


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
		if g["growth"]:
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
		"row": g.get("row", ""),
		"cmp_sim": g.get("cmp_sim", NAN),
		"max_sim": g.get("max_sim", NAN),
		"cleared": g.get("cleared", false),
		# Frames seen, gold by the live rule, by the spawn-time rule, where they differ.
		"gold_frames": Array(g.get("frames", PackedInt32Array())),
		"gold_live": g.get("gold_live", false),
		"gold_spawn": g.get("gold_spawn", false),
		"gain_last": g.get("gain_last", NAN),
		# The run ended (army fallen or time limit) before its row arrived (PR #6 review).
		"unfinished": not g.has("end_step"),
	}
	if g["chosen"]:
		r["value"] = g["pass_value"]
		r["gain"] = g["pass_gain"]
	var r0: int = g["range_step"]
	if r0 < 0 or g.get("cleared", false) or not g.has("end_step"):
		return r
	var window := maxf((g["end_step"] - r0) * SimWorld.DT, SimWorld.DT)
	r["window"] = snappedf(window, 0.01)
	for name in ["pos", "beat", "top"]:
		if g.has(name + "_step"):
			r[name + "_share"] = snappedf((g[name + "_step"] - r0) * SimWorld.DT / window, 0.001)
	return r
