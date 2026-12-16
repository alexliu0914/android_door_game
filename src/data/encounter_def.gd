class_name EncounterDef
extends RefCounted
## The rules a level's seeded encounter schedule is drawn from (levels.json "encounters", D24,
## ARCHITECTURE.md 4.12). EncounterSchedule turns them and a seed into gate rows, barrel rows and
## spike traps with their times.

## The first barrel row's time; negative means already that far along the lane at the start.
var opening_barrel_at: float
## When the first event after the opening barrel row is due.
var first_at: float
## Barrel rows the schedule opens with (the first at opening_barrel_at, the next from first_at on),
## so a lone soldier has grown on their rewards before the first gate row.
var opening_barrels: int = 1
var gate_min: int
var gate_max: int
## Barrel rows including the opening one.
var barrel_min: int
var barrel_max: int
var spike_min: int
var spike_max: int
## Spike traps only go in after this many seconds.
var spike_after: float
## Range of one raw gap between consecutive events, before density and fitting.
var gap_min: float
var gap_max: float
## Raw gaps are multiplied by a factor going from density_start to density_end over the run-up.
var density_start: float
var density_end: float
## Least seconds between any two consecutive events.
var min_gap: float
## Least seconds after a barrel row: break one and move over before the next.
var barrel_gap: float
## Least seconds between two gate rows in a row: read both, shoot one up, move over.
var gate_gap: float
## A spike trap sits in the middle of a gap at least twice this long.
var hazard_gap: float
## Most rows of one kind in a row.
var max_run: int


## The latest a row may enter the lane and still cross the squad's front, its depth included,
## before the boss clears the lane at the level's duration.
static func deadline(r: DataRegistry, level: LevelDef) -> float:
	var speed := maxf(r.battle.scroll_speed, 0.001)
	var depth := 0.0
	if r.gates != null:
		depth = r.gates.row_depth
	if r.obstacles != null:
		depth = maxf(depth, maxf(r.obstacles.depth, r.obstacles.spike_depth))
	return level.duration - (-r.battle.spawn_z + depth) / speed


static func from_dict(d: Dictionary) -> EncounterDef:
	var def := EncounterDef.new()
	def.opening_barrel_at = d["opening_barrel_at"]
	def.first_at = d["first_at"]
	def.opening_barrels = int(d.get("opening_barrels", 1))
	def.gate_min = int(d["gate_rows"]["min"])
	def.gate_max = int(d["gate_rows"]["max"])
	def.barrel_min = int(d["barrel_rows"]["min"])
	def.barrel_max = int(d["barrel_rows"]["max"])
	def.spike_min = int(d["spikes"]["min"])
	def.spike_max = int(d["spikes"]["max"])
	def.spike_after = d["spike_after"]
	def.gap_min = d["gap"]["min"]
	def.gap_max = d["gap"]["max"]
	def.density_start = d["density_start"]
	def.density_end = d["density_end"]
	def.min_gap = d["min_gap"]
	def.barrel_gap = d["barrel_gap"]
	def.gate_gap = d["gate_gap"]
	def.hazard_gap = d["hazard_gap"]
	def.max_run = int(d["max_run"])
	return def
