class_name GatesDef
extends RefCounted
## data/gates.json: gate row rhythm, the value budget the generator spends, growth gates and
## per-effect rounding and caps (GAME_BALANCE.md section 5). The generator itself is U2; this
## file only loads and exposes the numbers.

# rows
var first_delay: float
var row_interval: float
var min_gates: int
var max_gates: int
var row_depth: float
# budget
var budget_base: float
var budget_end: float
var rows_to_end: int
var best_min: float
var best_max: float
var other_min: float
var other_max: float
var negative_chance: float
var negative_neighbor: float
var negative_value: float
# growth
var growth_chance: float
var growth_steps: int
var growth_hp_per_step: float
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


static func from_dict(d: Dictionary) -> GatesDef:
	var def := GatesDef.new()
	var rows := d["rows"] as Dictionary
	def.first_delay = rows["first_delay"]
	def.row_interval = rows["interval"]
	def.min_gates = int(rows["min_gates"])
	def.max_gates = int(rows["max_gates"])
	def.row_depth = rows["depth"]
	var budget := d["budget"] as Dictionary
	def.budget_base = budget["base"]
	def.budget_end = budget["end"]
	def.rows_to_end = int(budget["rows_to_end"])
	def.best_min = budget["best_min"]
	def.best_max = budget["best_max"]
	def.other_min = budget["other_min"]
	def.other_max = budget["other_max"]
	def.negative_chance = budget["negative_chance"]
	def.negative_neighbor = budget["negative_neighbor"]
	def.negative_value = budget["negative_value"]
	var growth := d["growth"] as Dictionary
	def.growth_chance = growth["chance"]
	def.growth_steps = int(growth["steps"])
	def.growth_hp_per_step = growth["hp_per_step"]
	def.growth_max_levels = int(growth["max_levels"])
	def.growth_hp_per_level = growth["hp_per_level"]
	def.growth_reference_power = growth["reference_power"]
	def.growth_start_ratio = growth["start_ratio"]
	def.growth_negative_start_chance = growth["negative_start_chance"]
	def.growth_full_ratio = growth["full_ratio"]
	def._read_effects(d["effects"] as Dictionary)
	return def


## Cap of the additive bonus of an ATK, SPD or RANGE gate.
func bonus_cap(kind: GateEffect.Kind) -> float:
	return effect_cap[kind]


func _read_effects(effects: Dictionary) -> void:
	for key: String in ["count", "multiply", "atk", "spd", "range"]:
		var e := effects[key] as Dictionary
		effect_weight.append(e["weight"])
		effect_round.append(e["round"])
		effect_cap.append(e.get("cap", INF))
	multiply_plain_max = effects["multiply"]["plain_max"]
	range_amount = effects["range"]["amount"]
	range_value = effects["range"]["v"]
