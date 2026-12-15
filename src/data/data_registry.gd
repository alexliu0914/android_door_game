class_name DataRegistry
extends RefCounted
## Loads data/*.json once, validates it against data/schema/ plus the cross-file rules below,
## and turns string ids into indices. Validation happens here, at the boundary; the sim trusts
## a registry whose errors list is empty.

const DATA_DIR := "res://data"
const SCHEMA_DIR := "res://data/schema"
const FILES: PackedStringArray = ["units", "enemies", "battle", "gates", "bosses", "levels"]

var units: Array[UnitDef] = []
var enemies: Array[EnemyDef] = []
var battle: BattleDef
var gates: GatesDef
var bosses: Array[BossDef] = []
## In levels.json order; the first is the default level of a run.
var levels: Array[LevelDef] = []
## Every problem found, as "<file>: <path>: <problem>". Empty means the data is usable.
var errors := PackedStringArray()


## Reads <data_dir>/<FILES>.json.
static func load_dir(data_dir: String = DATA_DIR) -> DataRegistry:
	var docs := {}
	var registry := DataRegistry.new()
	for file in FILES:
		var path := data_dir.path_join(file + ".json")
		var parsed: Variant = _read_json(path, registry.errors)
		if parsed != null:
			docs[file] = parsed
	if registry.errors.is_empty():
		registry._build(docs)
	return registry


## Builds from already-parsed documents keyed by file name (FILES).
## Tests use this to run the sim on their own small definitions.
static func from_dicts(docs: Dictionary) -> DataRegistry:
	var registry := DataRegistry.new()
	registry._build(docs)
	return registry


func is_valid() -> bool:
	return errors.is_empty()


func unit_index(id: String) -> int:
	for i in units.size():
		if units[i].id == id:
			return i
	return -1


func enemy_index(id: String) -> int:
	for i in enemies.size():
		if enemies[i].id == id:
			return i
	return -1


func boss_index(id: String) -> int:
	for i in bosses.size():
		if bosses[i].id == id:
			return i
	return -1


## Index of the level with this id; an empty id means the first level. -1 if there is none.
func level_index(id: String) -> int:
	if id.is_empty():
		return 0 if not levels.is_empty() else -1
	for i in levels.size():
		if levels[i].id == id:
			return i
	return -1


func max_unit_radius() -> float:
	var r := 0.0
	for def in units:
		r = maxf(r, def.radius)
	return r


func max_enemy_radius() -> float:
	var r := 0.0
	for def in enemies:
		r = maxf(r, def.radius)
	return r


func _build(docs: Dictionary) -> void:
	for file in FILES:
		if not docs.has(file):
			errors.append("%s.json: file missing" % file)
			continue
		var schema: Variant = _read_json(SCHEMA_DIR.path_join(file + ".schema.json"), errors)
		if schema is Dictionary:
			for problem in SchemaValidator.validate(docs[file], schema as Dictionary, ""):
				errors.append("%s.json: %s" % [file, problem])
	if not errors.is_empty():
		return
	for d: Dictionary in docs["units"]["units"]:
		units.append(UnitDef.from_dict(d))
	for d: Dictionary in docs["enemies"]["enemies"]:
		enemies.append(EnemyDef.from_dict(d))
	_check_unique_ids()
	var battle_doc := docs["battle"] as Dictionary
	var unit := _resolve(unit_index(battle_doc["squad"]["unit"]), "squad.unit", "units.json")
	var enemy := _resolve(
		enemy_index(battle_doc["stress"]["enemy"]), "stress.enemy", "enemies.json"
	)
	if errors.is_empty():
		battle = BattleDef.from_dict(battle_doc, unit, enemy)
		_check_battle_rules()
	gates = GatesDef.from_dict(docs["gates"] as Dictionary)
	for k in gates.unit_gate_ids.size():
		var type := unit_index(gates.unit_gate_ids[k])
		if type < 0:
			errors.append("gates.json: effects.unit.units[%d]: no such id in units.json" % k)
		gates.unit_gate_types.append(type)
	_check_gates_rules()
	for d: Dictionary in docs["bosses"]["bosses"]:
		bosses.append(BossDef.from_dict(d))
	_build_levels(docs["levels"] as Dictionary)
	if battle != null:
		LevelRules.check(self, errors)


func _build_levels(doc: Dictionary) -> void:
	var items: Array = doc["levels"]
	for i in items.size():
		var d := items[i] as Dictionary
		var path := "levels.json: levels[%d]." % i
		var enemy := enemy_index(d["waves"]["enemy"])
		var boss := boss_index(d["boss"]["id"])
		if enemy < 0:
			errors.append(path + "waves.enemy: no such id in enemies.json")
		if boss < 0:
			errors.append(path + "boss.id: no such id in bosses.json")
		levels.append(LevelDef.from_dict(d, doc["reference_power"], enemy, boss))


func _check_unique_ids() -> void:
	var seen := {}
	for i in units.size():
		if seen.has(units[i].id):
			errors.append("units.json: units[%d].id: duplicate id '%s'" % [i, units[i].id])
		seen[units[i].id] = true
	seen.clear()
	for i in enemies.size():
		if seen.has(enemies[i].id):
			errors.append("enemies.json: enemies[%d].id: duplicate id '%s'" % [i, enemies[i].id])
		seen[enemies[i].id] = true


func _resolve(index: int, path: String, target: String) -> int:
	if index < 0:
		errors.append("battle.json: %s: no such id in %s" % [path, target])
	return index


func _check_battle_rules() -> void:
	var b := battle
	# The squad is clamped by its widest row; a row wider than the lane cannot be clamped.
	var row_width := (b.max_columns - 1) * b.formation_spacing + 2.0 * max_unit_radius()
	if row_width > b.lane_width:
		var problem := "a full row is %.2f m wide, lane is %.2f m" % [row_width, b.lane_width]
		errors.append("battle.json: squad.formation_max_width_ratio: " + problem)
	var most_soldiers := maxi(b.start_soldiers, b.stress_soldiers)
	if b.despawn_z <= b.rows_for(most_soldiers) * b.formation_spacing:
		errors.append("battle.json: arena.despawn_z: must lie behind the deepest formation row")


func _check_gates_rules() -> void:
	var g := gates
	_require(g.min_gates <= g.max_gates, "rows.min_gates", "must be <= rows.max_gates")
	_require(g.best_min <= g.best_max, "budget.best_min", "must be <= budget.best_max")
	_require(g.other_min <= g.other_max, "budget.other_min", "must be <= budget.other_max")
	_require(
		g.growth_start_ratio <= g.growth_full_ratio,
		"growth.start_ratio",
		"must be <= growth.full_ratio"
	)
	_require(
		g.multiply_plain_max >= 1.0 + g.effect_round[GateEffect.Kind.MULTIPLY],
		"effects.multiply.plain_max",
		"must allow at least one rounding step above x1"
	)
	_require(
		g.range_amount <= g.effect_cap[GateEffect.Kind.RANGE],
		"effects.range.amount",
		"must be <= effects.range.cap"
	)
	for kind: GateEffect.Kind in [GateEffect.Kind.ATK, GateEffect.Kind.SPD, GateEffect.Kind.RANGE]:
		_require(
			g.effect_round[kind] <= g.effect_cap[kind],
			"effects.%s.round" % GateEffect.Kind.keys()[kind].to_lower(),
			"must be <= its cap"
		)
	# COUNT has no cap, so as long as it can be drawn a row never runs out of effects.
	_require(
		g.effect_weight[GateEffect.Kind.COUNT] > 0.0, "effects.count.weight", "must be above 0"
	)
	_check_gate_steps()
	var crate_total := 0.0
	for w in g.crate_weight:
		crate_total += w
	_require(crate_total > 0.0, "crate.weights", "at least one reward must have a weight above 0")
	_require(g.crate_width <= battle_width(), "crate.width", "must fit the lane")


## Gates apply values snapped to their effect's round step, so any configured value a gate can
## show (a ceiling, a fixed amount, the room left under a cap) must already sit on a step, or it
## would show one value and give another.
func _check_gate_steps() -> void:
	var g := gates
	var mult := GateEffect.Kind.MULTIPLY
	var rng := GateEffect.Kind.RANGE
	var problem := "must be a whole number of round steps"
	# Multipliers start from x1, so 1 itself must be a whole number of steps.
	_require(_is_whole_steps(1.0, g.effect_round[mult]), "effects.multiply.round", "must divide 1")
	_require(
		_is_whole_steps(g.multiply_plain_max, g.effect_round[mult]),
		"effects.multiply.plain_max",
		problem
	)
	_require(_is_whole_steps(g.range_amount, g.effect_round[rng]), "effects.range.amount", problem)
	for kind: GateEffect.Kind in [GateEffect.Kind.ATK, GateEffect.Kind.SPD, GateEffect.Kind.RANGE]:
		var key: String = GateEffect.Kind.keys()[kind].to_lower()
		_require(
			_is_whole_steps(g.effect_cap[kind], g.effect_round[kind]),
			"effects.%s.cap" % key,
			problem
		)


func battle_width() -> float:
	return battle.lane_width if battle != null else INF


static func _is_whole_steps(value: float, step: float) -> bool:
	var steps := value / step
	return absf(steps - roundf(steps)) < 1e-4


func _require(ok: bool, path: String, problem: String) -> void:
	if not ok:
		errors.append("gates.json: %s: %s" % [path, problem])


static func _read_json(path: String, errors: PackedStringArray) -> Variant:
	if not FileAccess.file_exists(path):
		errors.append("%s: file not found" % path.get_file())
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		errors.append(
			"%s: line %d: %s" % [path.get_file(), json.get_error_line(), json.get_error_message()]
		)
		return null
	return json.data
