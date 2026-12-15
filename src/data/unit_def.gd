class_name UnitDef
extends RefCounted
## One soldier type from data/units.json. Index in DataRegistry.units is the sim's type_id.

var id: String
var display_name: String
var hp: float
var damage: float
var shots: int
var fire_rate: float
var attack_range: float
var power_cost: float
var row_priority: int
var radius: float
var projectile_speed: float
var projectile_radius: float
## Total angle in degrees a multi-shot volley fans out over; 0 fires every shot straight ahead.
var spread_deg: float
## English name for 3D labels such as unit gates (Label3D has no CJK font).
var label: String


static func from_dict(d: Dictionary) -> UnitDef:
	var def := UnitDef.new()
	def.id = d["id"]
	def.display_name = d["name"]
	def.hp = d["hp"]
	def.damage = d["damage"]
	def.shots = int(d["shots"])
	def.fire_rate = d["fire_rate"]
	def.attack_range = d["range"]
	def.power_cost = d["power_cost"]
	def.row_priority = int(d["row_priority"])
	def.radius = d["radius"]
	def.projectile_speed = d["projectile_speed"]
	def.projectile_radius = d["projectile_radius"]
	def.spread_deg = d["spread_deg"]
	def.label = d["label"]
	return def
