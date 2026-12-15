class_name BattleDef
extends RefCounted
## data/battle.json: the lane, the starting squad, P1's fixed-rhythm spawner (replaced by
## levels.json and LevelDirector in P3-2) and the stress scenario. Ids are already indices.

# arena
var lane_width: float
var scroll_speed: float
var spawn_z: float
var despawn_z: float
var melee_reach: float
# squad
var squad_unit: int
var start_soldiers: int
var formation_spacing: float
var formation_aspect: float
var formation_max_width_ratio: float
## Metres per second a soldier walks towards its formation slot.
var formation_move_speed: float
## Widest row that still fits formation_max_width_ratio of the lane (derived).
var max_columns: int
# spawner
var spawn_enemy: int
var first_delay: float
var spawn_interval: float
var batch_size: int
var batch_growth_every: int
var batch_growth: int
var max_batch: int
var aim_spread: float
# volley
## Shots of one unit type fired into one enemy column in one step that still spawn their own
## projectile; later ones merge into the last (ARCHITECTURE.md 4.9).
var merge_threshold: int
# stress
var stress_soldiers: int
var stress_enemies: int
var stress_projectiles: int
var stress_enemy_hp_scale: float


static func from_dict(d: Dictionary, unit_index: int, enemy_index: int) -> BattleDef:
	var def := BattleDef.new()
	var arena := d["arena"] as Dictionary
	def.lane_width = arena["lane_width"]
	def.scroll_speed = arena["scroll_speed"]
	def.spawn_z = arena["spawn_z"]
	def.despawn_z = arena["despawn_z"]
	def.melee_reach = arena["melee_reach"]
	var squad := d["squad"] as Dictionary
	def.squad_unit = unit_index
	def.start_soldiers = int(squad["start_soldiers"])
	def.formation_spacing = squad["formation_spacing"]
	def.formation_aspect = squad["formation_aspect"]
	def.formation_max_width_ratio = squad["formation_max_width_ratio"]
	def.formation_move_speed = squad["formation_move_speed"]
	# The epsilon keeps 14.4 / 0.5-style quotients from losing a column to float error.
	def.max_columns = (
		floori(def.lane_width * def.formation_max_width_ratio / def.formation_spacing + 1e-6) + 1
	)
	var spawner := d["spawner"] as Dictionary
	def.spawn_enemy = enemy_index
	def.first_delay = spawner["first_delay"]
	def.spawn_interval = spawner["interval"]
	def.batch_size = int(spawner["batch_size"])
	def.batch_growth_every = int(spawner["batch_growth_every"])
	def.batch_growth = int(spawner["batch_growth"])
	def.max_batch = int(spawner["max_batch"])
	def.aim_spread = spawner["aim_spread"]
	def.merge_threshold = int((d["volley"] as Dictionary)["merge_threshold"])
	var stress := d["stress"] as Dictionary
	def.stress_soldiers = int(stress["soldiers"])
	def.stress_enemies = int(stress["enemies"])
	def.stress_projectiles = int(stress["projectiles"])
	def.stress_enemy_hp_scale = stress["enemy_hp_scale"]
	return def


## Columns of the automatic formation for n soldiers: as wide as the aspect asks, then rows.
func columns_for(n: int) -> int:
	return clampi(ceili(sqrt(n * formation_aspect)), 1, max_columns)


func rows_for(n: int) -> int:
	return ceili(float(n) / columns_for(n))
