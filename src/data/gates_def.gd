class_name GatesDef
extends RefCounted
## data/gates.json: gate row rhythm, the value budget the generator spends, growth gates and
## per-effect rounding and caps (GAME_BALANCE.md section 5). The rhythm of the rows is in
## levels.json; this file only loads and exposes the numbers.

# rows
var min_gates: int
var max_gates: int
var row_depth: float
# budget
var budget_base: float
var budget_end: float
var best_min: float
var best_max: float
var other_min: float
var other_max: float
var negative_chance: float
var negative_neighbor: float
var negative_value: float
# growth
var growth_chance: float
var growth_max_levels: int
var growth_hp_per_level: float
var growth_reference_power: float
var growth_start_ratio: float
var growth_negative_start_chance: float
var growth_full_ratio: float
# effects, indexed by GateEffect.Kind
var effect_weight := PackedFloat32Array()
var effect_round := PackedFloat32Array()
## Cap of the additive bonus; INF for effects that are not bonuses.
var effect_cap := PackedFloat32Array()
var multiply_plain_max: float
var range_amount: float
var range_value: float
## Unit ids a unit gate may add (effects.unit.units) and, once DataRegistry resolved them, their
## type indices.
var unit_gate_ids := PackedStringArray()
var unit_gate_types := PackedInt32Array()
# seal (P3-8)
var seal_chance: float
var seal_value_ratio: float
## A seal's hit points are this many seconds of the expected power's fire.
var seal_hp_seconds: float
# divide (P3-10)
var divide_chance: float
var divide_divisor: int
# crate (P3-9)
var crate_width: float
var crate_depth: float
var crate_hp_seconds: float
var crate_count_ratio: float
var crate_buff_amount: float
var crate_buff_seconds: float
## Indexed by CrateReward.Kind.
var crate_weight := PackedFloat32Array()


static func from_dict(d: Dictionary) -> GatesDef:
	var def := GatesDef.new()
	var rows := d["rows"] as Dictionary
	def.min_gates = int(rows["min_gates"])
	def.max_gates = int(rows["max_gates"])
	def.row_depth = rows["depth"]
	var budget := d["budget"] as Dictionary
	def.budget_base = budget["base"]
	def.budget_end = budget["end"]
	def.best_min = budget["best_min"]
	def.best_max = budget["best_max"]
	def.other_min = budget["other_min"]
	def.other_max = budget["other_max"]
	def.negative_chance = budget["negative_chance"]
	def.negative_neighbor = budget["negative_neighbor"]
	def.negative_value = budget["negative_value"]
	var growth := d["growth"] as Dictionary
	def.growth_chance = growth["chance"]
	def.growth_max_levels = int(growth["max_levels"])
	def.growth_hp_per_level = growth["hp_per_level"]
	def.growth_reference_power = growth["reference_power"]
	def.growth_start_ratio = growth["start_ratio"]
	def.growth_negative_start_chance = growth["negative_start_chance"]
	def.growth_full_ratio = growth["full_ratio"]
	def._read_effects(d["effects"] as Dictionary)
	var seal := d["seal"] as Dictionary
	def.seal_chance = seal["chance"]
	def.seal_value_ratio = seal["value_ratio"]
	def.seal_hp_seconds = seal["hp_seconds"]
	var divide := d["divide"] as Dictionary
	def.divide_chance = divide["chance"]
	def.divide_divisor = int(divide["divisor"])
	def._read_crate(d["crate"] as Dictionary)
	return def


## Cap of the additive bonus of an ATK, SPD or RANGE gate.
func bonus_cap(kind: GateEffect.Kind) -> float:
	return effect_cap[kind]


func _read_effects(effects: Dictionary) -> void:
	for key: String in ["count", "multiply", "atk", "spd", "range", "unit"]:
		var e := effects[key] as Dictionary
		effect_weight.append(e["weight"])
		effect_round.append(e["round"])
		effect_cap.append(e.get("cap", INF))
	multiply_plain_max = effects["multiply"]["plain_max"]
	range_amount = effects["range"]["amount"]
	range_value = effects["range"]["v"]
	for id: String in effects["unit"]["units"]:
		unit_gate_ids.append(id)
	# DIVIDE is never drawn by weight: it only replaces negative COUNT gates (divide.chance).
	effect_weight.append(0.0)
	effect_round.append(1.0)
	effect_cap.append(INF)


func _read_crate(crate: Dictionary) -> void:
	crate_width = crate["width"]
	crate_depth = crate["depth"]
	crate_hp_seconds = crate["hp_seconds"]
	crate_count_ratio = crate["count_ratio"]
	crate_buff_amount = crate["buff_amount"]
	crate_buff_seconds = crate["buff_seconds"]
	var weights := crate["weights"] as Dictionary
	for key: String in ["count", "spd", "atk"]:
		crate_weight.append(weights[key])
