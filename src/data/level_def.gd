class_name LevelDef
extends RefCounted
## One level of data/levels.json (ARCHITECTURE.md 4.10). Ids are already indices. The power
## curve (GAME_BALANCE.md section 6) lives here as pure functions of the progress p, 0..1.

var id: String
var display_name: String
## Seconds from the start to the boss.
var duration: float
var start_power: float
var end_power: float
## Power of the starting squad, the unit hp_scale divides by (levels.json reference_power).
var reference_power: float
var wave_count: int
var wave_first_at: float
var wave_enemy: int
## Seconds an army of the expected power needs to clear one wave.
var wave_ttk: float
## Enemies of a wave appear within this many metres of the squad centre.
var wave_spread: float
var row_count: int
var row_first_at: float
var row_interval: float
var barrel_count: int
## May be negative: a row due before the start is already that far along the lane.
var barrel_first_at: float
var barrel_interval: float
var spike_count: int
## May be negative like barrel_first_at.
var spike_first_at: float
var spike_interval: float
var boss: int
var boss_ttk: float


static func from_dict(
	d: Dictionary, p_reference_power: float, enemy_index: int, boss_index: int
) -> LevelDef:
	var def := LevelDef.new()
	def.id = d["id"]
	def.display_name = d["name"]
	def.duration = d["duration"]
	def.start_power = d["start_power"]
	def.end_power = d["end_power"]
	def.reference_power = p_reference_power
	var waves := d["waves"] as Dictionary
	def.wave_count = int(waves["count"])
	def.wave_first_at = waves["first_at"]
	def.wave_enemy = enemy_index
	def.wave_ttk = waves["ttk"]
	def.wave_spread = waves["spread"]
	var rows := d["gate_rows"] as Dictionary
	def.row_count = int(rows["count"])
	def.row_first_at = rows["first_at"]
	def.row_interval = rows["interval"]
	var barrels := d["barrel_rows"] as Dictionary
	def.barrel_count = int(barrels["count"])
	def.barrel_first_at = barrels["first_at"]
	def.barrel_interval = barrels["interval"]
	var spikes := d["spikes"] as Dictionary
	def.spike_count = int(spikes["count"])
	def.spike_first_at = spikes["first_at"]
	def.spike_interval = spikes["interval"]
	var boss_doc := d["boss"] as Dictionary
	def.boss = boss_index
	def.boss_ttk = boss_doc["ttk"]
	return def


## Progress 0..1 after `seconds` of the level.
func progress(seconds: float) -> float:
	return clampf(seconds / duration, 0.0, 1.0)


## Power a player who keeps up is expected to have at progress p: exponential from start_power
## to end_power.
func expected_power(p: float) -> float:
	return start_power * pow(end_power / start_power, clampf(p, 0.0, 1.0))


## Enemy hit points, growth gate costs and other firepower costs scale with this.
func hp_scale(p: float) -> float:
	return expected_power(p) / reference_power


## Seconds between waves: they spread evenly from first_at up to the boss.
func wave_interval() -> float:
	return (duration - wave_first_at) / float(maxi(wave_count, 1))


## When wave k (0-based) is due.
func wave_time(k: int) -> float:
	return wave_first_at + k * wave_interval()


func row_time(k: int) -> float:
	return row_first_at + k * row_interval


func barrel_time(k: int) -> float:
	return barrel_first_at + k * barrel_interval


func spike_time(k: int) -> float:
	return spike_first_at + k * spike_interval


## Enemies in one wave: their total hit points are expected_power(p) x ttk, the same count at
## every p because enemy hit points follow hp_scale(p).
func wave_size(enemy_hp: float) -> int:
	return maxi(1, roundi(reference_power * wave_ttk / enemy_hp))


## Boss hit points: the end power for boss.ttk seconds (GAME_BALANCE.md section 7).
func boss_hp() -> float:
	return end_power * boss_ttk
