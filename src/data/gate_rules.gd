class_name GateRules
extends RefCounted
## Cross-field rules of gates.json (ARCHITECTURE.md 5, 4.11): every template gate names a known
## effect, its values sit on the effect's rounding step and inside its cap, and a growth gate
## rises. Also resolves unit gate ids to unit indices.

const FILE := "gates.json: "


static func check(r: DataRegistry, errors: PackedStringArray) -> void:
	var g := r.gates
	var mult := GateEffect.Kind.MULTIPLY
	if not _whole_steps(1.0, g.effect_round[mult]):
		errors.append(FILE + "effects.multiply.round: must divide 1")
	for kind: int in [GateEffect.Kind.ATK, GateEffect.Kind.SPD, GateEffect.Kind.RANGE]:
		if not _whole_steps(g.effect_cap[kind], g.effect_round[kind]):
			errors.append(
				(
					FILE
					+ (
						"effects.%s.cap: must be a whole number of round steps"
						% GateEffect.KEYS[kind]
					)
				)
			)
	if g.scale_cap < g.scale_floor:
		errors.append(FILE + "scale.cap: must be >= scale.floor")
	var total := 0.0
	for t in g.templates.size():
		total += g.templates[t].weight
		for k in g.templates[t].gates.size():
			var path := FILE + "templates[%d].gates[%d]." % [t, k]
			_check_spec(r, g.templates[t].gates[k], path, errors)
	if total <= 0.0:
		errors.append(FILE + "templates: at least one template must have a weight above 0")


static func _check_spec(
	r: DataRegistry, spec: GateTemplate.Spec, path: String, errors: PackedStringArray
) -> void:
	if spec.kind < 0:
		errors.append(path + "effect: unknown effect '%s'" % spec.effect_name)
		return
	if spec.kind == GateEffect.Kind.UNIT:
		spec.unit = r.unit_index(spec.unit_id)
		if spec.unit < 0:
			errors.append(path + "unit: no such id in units.json")
	elif not spec.unit_id.is_empty():
		errors.append(path + "unit: only a unit gate names a unit")
	if not spec.risk_name.is_empty():
		_check_risk(spec, path, errors)
	elif spec.is_growth():
		if spec.top <= spec.start:
			errors.append(path + "top: a growth gate must rise, top above start")
		if spec.seal_seconds > 0.0:
			errors.append(path + "seal_seconds: a sealed gate does not grow")
	_check_values(r.gates, spec, path, errors)


## A risk gate is a soldier or divide growth gate whose top (and, for soldiers, start) come from
## its row; it names no top of its own.
static func _check_risk(spec: GateTemplate.Spec, path: String, errors: PackedStringArray) -> void:
	spec.risk = GatesDef.RISKS.find(spec.risk_name)
	if spec.risk < 0:
		errors.append(path + "risk: one of low, normal, high")
	if spec.kind != GateEffect.Kind.COUNT and spec.kind != GateEffect.Kind.DIVIDE:
		errors.append(path + "risk: only soldier and divide gates take a risk")
	if not is_nan(spec.top):
		errors.append(path + "top: a risk gate takes its top from its row")
	if spec.kind == GateEffect.Kind.COUNT and spec.start != 0.0:
		errors.append(path + "start: a soldier risk gate takes its start from its row")
	if spec.seal_seconds > 0.0:
		errors.append(path + "seal_seconds: a sealed gate does not grow")


static func _check_values(
	g: GatesDef, spec: GateTemplate.Spec, path: String, errors: PackedStringArray
) -> void:
	var kind := spec.kind
	var round_step := g.effect_round[kind]
	match kind:
		GateEffect.Kind.MULTIPLY:
			for v in _values(spec):
				if v < 1.0 or not _whole_steps(v, round_step):
					errors.append(path + "a multiplier must be at least 1 and on its round step")
		GateEffect.Kind.DIVIDE:
			if spec.start > -1.0 or not _whole_steps(spec.start, 1.0):
				errors.append(
					path + "start: a divide gate starts at a whole number <= -1 (-1 is ÷2)"
				)
		GateEffect.Kind.ATK, GateEffect.Kind.SPD, GateEffect.Kind.RANGE:
			for v in _values(spec):
				if v <= 0.0 or v > g.effect_cap[kind] + 1e-6 or not _whole_steps(v, round_step):
					errors.append(
						path + "a bonus must be above 0, within its cap, on its round step"
					)
		_:
			if not spec.is_growth() and spec.start == 0.0:
				errors.append(path + "start: a plain soldier gate must not be 0")


static func _values(spec: GateTemplate.Spec) -> PackedFloat32Array:
	var out := PackedFloat32Array([spec.start])
	if not is_nan(spec.top):
		out.append(spec.top)
	return out


static func _whole_steps(value: float, step: float) -> bool:
	var steps := value / step
	return absf(steps - roundf(steps)) < 1e-4
