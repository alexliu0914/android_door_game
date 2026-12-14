class_name EnemyDef
extends RefCounted
## One enemy type from data/enemies.json. Index in DataRegistry.enemies is the sim's type_id.

var id: String
var display_name: String
var hp: float
var speed: float
var armor: float
var melee_dps: float
var coins: int
var radius: float


static func from_dict(d: Dictionary) -> EnemyDef:
	var def := EnemyDef.new()
	def.id = d["id"]
	def.display_name = d["name"]
	def.hp = d["hp"]
	def.speed = d["speed"]
	def.armor = d["armor"]
	def.melee_dps = d["melee_dps"]
	def.coins = int(d["coins"])
	def.radius = d["radius"]
	return def
