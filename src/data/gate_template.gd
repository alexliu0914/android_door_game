class_name GateTemplate
extends RefCounted
## One row template of gates.json (D23, ARCHITECTURE.md 4.11): a designed trade-off of 1 to 3
## gates, drawn by weight. Values of count, unit and divide tops are multiples of the army's
## effective head count N; multiply and bonus values are absolute.

var weight: float
var gates: Array[Spec] = []


## One gate of a template. A gate with a top is a growth gate from start to top.
class Spec:
	extends RefCounted
	## GateEffect.Kind, or -1 for an unknown effect name (DataRegistry reports it).
	var kind: int = -1
	var effect_name: String
	var start: float
	## NAN for a plain gate.
	var top: float = NAN
	## Hit points of a seal in seconds of the army's fire; 0 for an open gate.
	var seal_seconds: float = 0.0
	## Unit a UNIT gate adds: id as written, index once DataRegistry resolved it.
	var unit_id: String = ""
	var unit: int = -1

	func is_growth() -> bool:
		return not is_nan(top)


static func from_dict(d: Dictionary) -> GateTemplate:
	var t := GateTemplate.new()
	t.weight = d["weight"]
	for g: Dictionary in d["gates"]:
		var spec := Spec.new()
		spec.effect_name = g["effect"]
		spec.kind = GateEffect.KEYS.find(spec.effect_name)
		spec.start = g["start"]
		spec.top = g.get("top", NAN)
		spec.seal_seconds = g.get("seal_seconds", 0.0)
		spec.unit_id = g.get("unit", "")
		t.gates.append(spec)
	return t
