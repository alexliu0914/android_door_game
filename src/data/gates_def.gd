class_name GatesDef
extends RefCounted
## data/gates.json: row templates, growth gate cost and per-effect rounding and caps (D22,
## GAME_BALANCE.md section 11). The rhythm of the rows is in levels.json.

var row_depth: float
## The effective head count N gate values scale with is never below this.
var scale_floor: int
## Seconds of the whole army's fire that raise a growth gate from bottom to top.
var growth_fill_seconds: float
var growth_max_levels: int
# effects, indexed by GateEffect.Kind
var effect_round := PackedFloat32Array()
## Cap of the additive bonus; INF for effects that are not bonuses.
var effect_cap := PackedFloat32Array()
var templates: Array[GateTemplate] = []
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
	def.row_depth = d["rows"]["depth"]
	def.scale_floor = int(d["scale"]["floor"])
	def.growth_fill_seconds = d["growth"]["fill_seconds"]
	def.growth_max_levels = int(d["growth"]["max_levels"])
	var effects := d["effects"] as Dictionary
	for key in GateEffect.KEYS:
		var e := effects[key] as Dictionary
		def.effect_round.append(e["round"])
		def.effect_cap.append(e.get("cap", INF))
	for t: Dictionary in d["templates"]:
		def.templates.append(GateTemplate.from_dict(t))
	def._read_crate(d["crate"] as Dictionary)
	return def


## Cap of the additive bonus of an ATK, SPD or RANGE gate.
func bonus_cap(kind: GateEffect.Kind) -> float:
	return effect_cap[kind]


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
