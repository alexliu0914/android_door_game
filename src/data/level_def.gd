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
## The seeded schedule's rules (D24), or null when the fixed gate_rows/barrel_rows/spikes apply.
var encounters: EncounterDef = null
var boss: int
## Expected fire power of an army keeping up with the level, by level time (P4-A1.5): what growth
## gates are priced against instead of the player's own fire. Points (seconds, power), sorted.
var growth_power_at_seconds := PackedFloat32Array()
var growth_power_value := PackedFloat32Array()
## Seconds of end_power the boss's hit points stand for, at the reference army (see boss_hp).
var boss_ttk: float
## How boss hit points follow the army's power: 0 not at all (end_power x ttk), 1 in proportion.
var boss_power_exponent: float = 0.0
## Bounds of the boss's hit points in seconds of end_power; 0 leaves that side open.
var boss_min_ttk: float = 0.0
var boss_max_ttk: float = 0.0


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
	if d.has("gate_rows"):
		var rows := d["gate_rows"] as Dictionary
		def.row_count = int(rows["count"])
		def.row_first_at = rows["first_at"]
		def.row_interval = rows["interval"]
	if d.has("barrel_rows"):
		var barrels := d["barrel_rows"] as Dictionary
		def.barrel_count = int(barrels["count"])
		def.barrel_first_at = barrels["first_at"]
		def.barrel_interval = barrels["interval"]
	if d.has("spikes"):
		var spikes := d["spikes"] as Dictionary
		def.spike_count = int(spikes["count"])
		def.spike_first_at = spikes["first_at"]
		def.spike_interval = spikes["interval"]
	if d.has("encounters"):
		def.encounters = EncounterDef.from_dict(d["encounters"])
	for point: Dictionary in d["growth_power"]:
		def.growth_power_at_seconds.append(point["at"])
		def.growth_power_value.append(point["power"])
	var boss_doc := d["boss"] as Dictionary
	def.boss = boss_index
	def.boss_ttk = boss_doc["ttk"]
	def.boss_power_exponent = boss_doc.get("power_exponent", 0.0)
	def.boss_min_ttk = boss_doc.get("min_ttk", 0.0)
	def.boss_max_ttk = boss_doc.get("max_ttk", 0.0)
	return def


## Expected fire power at `seconds` of the level: log-linear between the growth_power points (power
## grows by a factor, not by a sum), the end points beyond them.
func growth_power(seconds: float) -> float:
	var at := growth_power_at_seconds
	var power := growth_power_value
	var last := at.size() - 1
	if seconds <= at[0]:
		return power[0]
	if seconds >= at[last]:
		return power[last]
	var k := at.bsearch(seconds, true) - 1
	var f := (seconds - at[k]) / (at[k + 1] - at[k])
	return power[k] * pow(power[k + 1] / power[k], f)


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


## Boss hit points for an army of `power` (GAME_BALANCE.md section 7, D24): end_power for boss.ttk
## seconds, scaled by (power / end_power)^power_exponent and kept within [min_ttk, max_ttk]
## seconds of end_power. An exponent below 1 makes a stronger army face a harder boss without
## erasing its lead: it still kills faster.
func boss_hp(power: float) -> float:
	var seconds := boss_ttk
	if boss_power_exponent > 0.0:
		seconds *= pow(maxf(power, 1.0) / end_power, boss_power_exponent)
	if boss_min_ttk > 0.0:
		seconds = maxf(seconds, boss_min_ttk)
	if boss_max_ttk > 0.0:
		seconds = minf(seconds, boss_max_ttk)
	return end_power * seconds
