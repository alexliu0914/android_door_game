class_name BattleDef
extends RefCounted
## data/battle.json: the lane, the starting squad, volley merging, the stress scenario, the boss
## aim, the boss-fight refill and the combo window. Waves come from levels.json (LevelDef). Ids
## are already indices.

const SHAPE_ROWS := 0
const SHAPE_CIRCLE := 1
const SHAPES: PackedStringArray = ["rows", "circle"]

# arena
var lane_width: float
var scroll_speed: float
var spawn_z: float
var despawn_z: float
var melee_reach: float
## Enemies appear up to this many metres beyond spawn_z, so a wave arrives staggered.
var spawn_depth: float
# squad
var squad_unit: int
var start_soldiers: int
var formation_spacing: float
var formation_aspect: float
var formation_max_width_ratio: float
## Metres per second a soldier walks towards its formation slot.
var formation_move_speed: float
## SHAPE_ROWS: rows as wide as the aspect asks (P2); SHAPE_CIRCLE: a dense round formation (D23).
var formation_shape: int
## Share of the formation's half-width that may be squeezed against the lane edge (D23).
var squeeze_ratio: float
## Widest row that still fits formation_max_width_ratio of the lane (derived).
var max_columns: int
# volley
## Shots of one unit type fired into one enemy column in one step that still spawn their own
## projectile; later ones merge into the last (ARCHITECTURE.md 4.9).
var merge_threshold: int
# stress
var stress_enemy: int
var stress_soldiers: int
var stress_enemies: int
var stress_projectiles: int
var stress_enemy_hp_scale: float
## P4-A3 (D28, ARCHITECTURE.md 4.16): the widest angle, in degrees, a soldier turns its shot
## towards the boss (0 keeps every shot straight), and the factor on the boss's hit points that
## makes up for the extra hits.
var boss_aim_max_deg: float
var boss_hp_mult: float
## P4-A5 (D32, ARCHITECTURE.md 4.18): during the boss fight the reserve refills the field only
## after this many seconds without a casualty, then at this many soldiers a second; and the most
## soldiers the one emergency reinforcement of a fight sends to an emptied field.
var boss_refill_wait: float
var boss_refill_rate: float
var boss_rescue_max: int
## Seconds a combo survives without a kill (P3-6).
var combo_window: float
## Weapon tiers (P3-14): per tier the damage and fire-rate multipliers and the bullets' look.
var weapon_damage := PackedFloat32Array()
var weapon_rate := PackedFloat32Array()
var weapon_look := PackedInt32Array()


static func from_dict(d: Dictionary, unit_index: int, stress_enemy_index: int) -> BattleDef:
	var def := BattleDef.new()
	var arena := d["arena"] as Dictionary
	def.lane_width = arena["lane_width"]
	def.scroll_speed = arena["scroll_speed"]
	def.spawn_z = arena["spawn_z"]
	def.despawn_z = arena["despawn_z"]
	def.melee_reach = arena["melee_reach"]
	def.spawn_depth = arena["spawn_depth"]
	var squad := d["squad"] as Dictionary
	def.squad_unit = unit_index
	def.start_soldiers = int(squad["start_soldiers"])
	def.formation_spacing = squad["formation_spacing"]
	def.formation_aspect = squad["formation_aspect"]
	def.formation_max_width_ratio = squad["formation_max_width_ratio"]
	def.formation_move_speed = squad["formation_move_speed"]
	def.formation_shape = SHAPES.find(squad["shape"])
	def.squeeze_ratio = squad["squeeze_ratio"]
	# The epsilon keeps 14.4 / 0.5-style quotients from losing a column to float error.
	def.max_columns = (
		floori(def.lane_width * def.formation_max_width_ratio / def.formation_spacing + 1e-6) + 1
	)
	def.merge_threshold = int((d["volley"] as Dictionary)["merge_threshold"])
	var stress := d["stress"] as Dictionary
	def.stress_enemy = stress_enemy_index
	def.stress_soldiers = int(stress["soldiers"])
	def.stress_enemies = int(stress["enemies"])
	def.stress_projectiles = int(stress["projectiles"])
	def.stress_enemy_hp_scale = stress["enemy_hp_scale"]
	var aim := d["boss_aim"] as Dictionary
	def.boss_aim_max_deg = aim["max_deg"]
	def.boss_hp_mult = aim["boss_hp_mult"]
	var refill := d["boss_refill"] as Dictionary
	def.boss_refill_wait = refill["wait"]
	def.boss_refill_rate = refill["rate"]
	def.boss_rescue_max = int(refill["rescue_max"])
	def.combo_window = (d["combo"] as Dictionary)["window"]
	for tier: Dictionary in d["weapon_tiers"]:
		def.weapon_damage.append(tier["damage"])
		def.weapon_rate.append(tier["rate"])
		def.weapon_look.append(int(tier["look"]))
	return def


## Columns of the automatic formation for n soldiers: as wide as the aspect asks, then rows.
func columns_for(n: int) -> int:
	return clampi(ceili(sqrt(n * formation_aspect)), 1, max_columns)


func rows_for(n: int) -> int:
	return ceili(float(n) / columns_for(n))


## Radius of a round formation of n soldiers packed on a hexagonal grid, estimated from its area
## (each soldier takes spacing^2 x sqrt(3) / 2). The sim lays out the exact grid points.
func circle_radius(n: int) -> float:
	return formation_spacing * sqrt(maxf(n, 1) * sqrt(3.0) * 0.5 / PI)


## Depth of the formation of n soldiers, front to back.
func formation_depth(n: int) -> float:
	if formation_shape == SHAPE_CIRCLE:
		return 2.0 * circle_radius(n)
	return rows_for(n) * formation_spacing
