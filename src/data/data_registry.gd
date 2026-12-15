class_name DataRegistry
extends RefCounted
## Loads data/*.json once, validates it against data/schema/ plus the cross-file rules below,
## and turns string ids into indices. Validation happens here, at the boundary; the sim trusts
## a registry whose errors list is empty.

const DATA_DIR := "res://data"
const SCHEMA_DIR := "res://data/schema"
const FILES: PackedStringArray = [
	"units", "enemies", "battle", "gates", "bosses", "levels", "obstacles"
]

var units: Array[UnitDef] = []
var enemies: Array[EnemyDef] = []
var battle: BattleDef
var gates: GatesDef
var obstacles: ObstaclesDef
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
	GateRules.check(self, errors)
	obstacles = ObstaclesDef.from_dict(docs["obstacles"] as Dictionary)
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
	if b.formation_shape < 0:
		errors.append("battle.json: squad.shape: must be one of %s" % ", ".join(BattleDef.SHAPES))
	# The squad is clamped by its widest row; a row wider than the lane cannot be clamped.
	var row_width := (b.max_columns - 1) * b.formation_spacing + 2.0 * max_unit_radius()
	if b.formation_shape == BattleDef.SHAPE_ROWS and row_width > b.lane_width:
		var problem := "a full row is %.2f m wide, lane is %.2f m" % [row_width, b.lane_width]
		errors.append("battle.json: squad.formation_max_width_ratio: " + problem)
	var most_soldiers := maxi(b.start_soldiers, b.stress_soldiers)
	if b.despawn_z <= b.formation_depth(most_soldiers):
		errors.append("battle.json: arena.despawn_z: must lie behind the deepest formation row")


func battle_width() -> float:
	return battle.lane_width if battle != null else INF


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
