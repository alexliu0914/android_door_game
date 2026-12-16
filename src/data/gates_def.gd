class_name GatesDef
extends RefCounted
## data/gates.json: row templates, growth gate cost and per-effect rounding and caps (D23,
## GAME_BALANCE.md section 11). The rhythm of the rows is in levels.json.

## Risk names of gates.json growth.risks, in the order of risk_top and risk_positive_at.
const RISKS: PackedStringArray = ["low", "normal", "high"]

var row_depth: float
## The effective head count N gate values scale with is never below scale_floor nor above
## scale_cap, so gate numbers do not compound without end once the army is large.
var scale_floor: int
var scale_cap: int
## A growth gate's full durability is the level's expected fire power x the shooting window x
## hit_rate x fill_share x durability_scale (P4-A1.5, ARCHITECTURE.md 4.14): the share of the
## expected army's fire that lands on the gate, and where in the window that army fills it.
var growth_hit_rate: float
var growth_fill_share: float
var growth_durability_scale: float
## Risk gates (P4-A1.5): the row's comparable safe gain B, or reference_safe x N when the row has
## none; top = risk_top x B; the start is set so the gate turns positive at risk_positive_at of its
## climb, but loses at most max_loss of the army's real head count.
var growth_reference_safe: float
var growth_max_loss: float
var risk_top := PackedFloat32Array()
var risk_positive_at := PackedFloat32Array()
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
	def.growth_hit_rate = d["growth"]["hit_rate"]
	def.growth_fill_share = d["growth"]["fill_share"]
	def.growth_durability_scale = d["growth"]["durability_scale"]
	def.growth_reference_safe = d["growth"]["reference_safe"]
	def.growth_max_loss = d["growth"]["max_loss"]
	for name in RISKS:
		var risk := d["growth"]["risks"][name] as Dictionary
		def.risk_top.append(risk["top"])
		def.risk_positive_at.append(risk["positive_at"])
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
