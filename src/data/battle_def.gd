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
var formation_columns: int
var formation_spacing: float
# spawner
var spawn_enemy: int
var first_delay: float
var spawn_interval: float
var batch_size: int
var batch_growth_every: int
var batch_growth: int
var max_batch: int
var aim_spread: float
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
	def.formation_columns = int(squad["formation_columns"])
	def.formation_spacing = squad["formation_spacing"]
	var spawner := d["spawner"] as Dictionary
	def.spawn_enemy = enemy_index
	def.first_delay = spawner["first_delay"]
	def.spawn_interval = spawner["interval"]
	def.batch_size = int(spawner["batch_size"])
	def.batch_growth_every = int(spawner["batch_growth_every"])
	def.batch_growth = int(spawner["batch_growth"])
	def.max_batch = int(spawner["max_batch"])
	def.aim_spread = spawner["aim_spread"]
	var stress := d["stress"] as Dictionary
	def.stress_soldiers = int(stress["soldiers"])
	def.stress_enemies = int(stress["enemies"])
	def.stress_projectiles = int(stress["projectiles"])
	def.stress_enemy_hp_scale = stress["enemy_hp_scale"]
	return def
