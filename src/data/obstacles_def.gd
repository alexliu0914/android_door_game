class_name ObstaclesDef
extends RefCounted
## data/obstacles.json: barrel rows on the lane (P3-13, D22, ARCHITECTURE.md 4.11). Rewards are
## indexed by CrateReward.Kind.

var row_min: int
var row_max: int
## Space between two barrels of a row, narrower than a soldier so a row cannot be slipped through.
var gap: float
var depth: float
## Hit points of a barrel at p = 0; later ones scale with hp_scale(p).
var hp_base: float
## Each barrel's hit points vary by up to this fraction either way.
var hp_spread: float
var reward_chance: float
## The first rows always carry rewards, so the opening has reinforcements to win.
var early_rows: int
var reward_weight := PackedFloat32Array()
## Reinforcements of a COUNT barrel, as a multiple of the effective head count.
var count_ratio: float
var buff_amount: float
var buff_seconds: float


static func from_dict(d: Dictionary) -> ObstaclesDef:
	var def := ObstaclesDef.new()
	var b := d["barrels"] as Dictionary
	def.row_min = int(b["row_min"])
	def.row_max = int(b["row_max"])
	def.gap = b["gap"]
	def.depth = b["depth"]
	def.hp_base = b["hp_base"]
	def.hp_spread = b["hp_spread"]
	def.reward_chance = b["reward_chance"]
	def.early_rows = int(b["early_rows"])
	var rewards := b["rewards"] as Dictionary
	for key: String in ["count", "spd", "atk", "weapon"]:
		def.reward_weight.append(rewards[key]["weight"])
	def.count_ratio = rewards["count"]["ratio"]
	def.buff_amount = b["buff_amount"]
	def.buff_seconds = b["buff_seconds"]
	return def


## Width of one barrel in a row of n across a lane.
func barrel_width(lane_width: float, n: int) -> float:
	return lane_width / float(n) - gap
