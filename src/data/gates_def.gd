class_name GatesDef
extends RefCounted
## data/gates.json: row templates, growth gate cost and per-effect rounding and caps (D23,
## GAME_BALANCE.md section 11). The rhythm of the rows is in levels.json.

var row_depth: float
## The effective head count N gate values scale with is never below scale_floor nor above
## scale_cap, so gate numbers do not compound without end once the army is large.
var scale_floor: int
var scale_cap: int
## Seconds of the whole army's fire that raise a growth gate from bottom to top.
var growth_fill_seconds: float
var growth_max_levels: int
# effects, indexed by GateEffect.Kind
var effect_round := PackedFloat32Array()
## Cap of the additive bonus; INF for effects that are not bonuses.
var effect_cap := PackedFloat32Array()
var templates: Array[GateTemplate] = []


static func from_dict(d: Dictionary) -> GatesDef:
	var def := GatesDef.new()
	def.row_depth = d["rows"]["depth"]
	def.scale_floor = int(d["scale"]["floor"])
	def.scale_cap = int(d["scale"]["cap"])
	def.growth_fill_seconds = d["growth"]["fill_seconds"]
	def.growth_max_levels = int(d["growth"]["max_levels"])
	var effects := d["effects"] as Dictionary
	for key in GateEffect.KEYS:
		var e := effects[key] as Dictionary
		def.effect_round.append(e["round"])
		def.effect_cap.append(e.get("cap", INF))
	for t: Dictionary in d["templates"]:
		def.templates.append(GateTemplate.from_dict(t))
	return def


## Cap of the additive bonus of an ATK, SPD or RANGE gate.
func bonus_cap(kind: GateEffect.Kind) -> float:
	return effect_cap[kind]
