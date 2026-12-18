class_name ObstaclesDef
extends RefCounted
## data/obstacles.json: barrel rows on the lane (P3-13, D23, ARCHITECTURE.md 4.11). Rewards are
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
## Most weapon barrels the early rows may hold between them (P4-A4.5, D31): one fewer than the
## tiers to climb, so the opening alone never gives the top weapon.
var early_weapon_max: int
## A run that has shown no weapon barrel yet gets one in the first later row that reaches the
## squad by this level time, in seconds; 0 turns the offer off.
var weapon_offer_by: float
var reward_weight := PackedFloat32Array()
## Reinforcements of a COUNT barrel, as a multiple of the effective head count.
var count_ratio: float
var buff_amount: float
var buff_seconds: float
## Share of barrels that are explosive (P3-17); they carry no reward.
var explosive_chance: float
var explosion_radius: float
## Blast damage as a multiple of a barrel's base hit points at the time (hp_base x hp_scale).
var explosion_damage_ratio: float
# spikes (P3-16)
var spike_width_min: float
var spike_width_max: float
var spike_depth: float
var spike_period: float
## Share of each cycle the spikes are out.
var spike_on_fraction: float
## Share of traps whose spikes are always out.
var spike_static_chance: float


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
	def.early_weapon_max = int(b["early_weapon_max"])
	def.weapon_offer_by = b["weapon_offer_by"]
	var rewards := b["rewards"] as Dictionary
	for key: String in ["count", "spd", "atk", "weapon"]:
		def.reward_weight.append(rewards[key]["weight"])
	def.count_ratio = rewards["count"]["ratio"]
	def.buff_amount = b["buff_amount"]
	def.buff_seconds = b["buff_seconds"]
	def.explosive_chance = b["explosive_chance"]
	def.explosion_radius = d["explosion"]["radius"]
	def.explosion_damage_ratio = d["explosion"]["damage_ratio"]
	var spikes := d["spikes"] as Dictionary
	def.spike_width_min = spikes["width_min"]
	def.spike_width_max = spikes["width_max"]
	def.spike_depth = spikes["depth"]
	def.spike_period = spikes["period"]
	def.spike_on_fraction = spikes["on_fraction"]
	def.spike_static_chance = spikes["static_chance"]
	return def


## Width of one barrel in a row of n across a lane.
func barrel_width(lane_width: float, n: int) -> float:
	return lane_width / float(n) - gap
