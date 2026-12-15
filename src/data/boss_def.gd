class_name BossDef
extends RefCounted
## One boss of data/bosses.json (ARCHITECTURE.md 4.10). Per-phase values are packed arrays
## indexed by phase; phase k + 1 starts when hp falls to phase_thresholds[k] of the maximum.

var id: String
var display_name: String
## English name for 3D labels (Label3D has no CJK font).
var label: String
var width: float
var depth: float
var home_z: float
var enter_speed: float
var return_speed: float
## How far past the squad's front line (z = 0) a charge runs before it turns back.
var charge_end_z: float
var phase_thresholds := PackedFloat32Array()
var telegraph := PackedFloat32Array()
var cooldown := PackedFloat32Array()
var charge_speed := PackedFloat32Array()
var strip_width := PackedFloat32Array()
var hit_ratio := PackedFloat32Array()
## Enrage, the boss fight's time limit: after enrage_after seconds of the fight its rest and
## warning shrink, over enrage_ramp seconds, to enrage_cooldown and enrage_telegraph (>= 0.8 s by
## schema, so every charge stays visible and dodgeable).
var enrage_after: float
var enrage_ramp: float
var enrage_cooldown: float
var enrage_telegraph: float


static func from_dict(d: Dictionary) -> BossDef:
	var def := BossDef.new()
	def.id = d["id"]
	def.display_name = d["name"]
	def.label = d["label"]
	def.width = d["width"]
	def.depth = d["depth"]
	def.home_z = d["home_z"]
	def.enter_speed = d["enter_speed"]
	def.return_speed = d["return_speed"]
	def.charge_end_z = d["charge_end_z"]
	for t: float in d["phase_thresholds"]:
		def.phase_thresholds.append(t)
	for phase: Dictionary in d["phases"]:
		def.telegraph.append(phase["telegraph"])
		def.cooldown.append(phase["cooldown"])
		def.charge_speed.append(phase["charge_speed"])
		def.strip_width.append(phase["strip_width"])
		def.hit_ratio.append(phase["hit_ratio"])
	var enrage := d["enrage"] as Dictionary
	def.enrage_after = enrage["after"]
	def.enrage_ramp = enrage["ramp"]
	def.enrage_cooldown = enrage["cooldown"]
	def.enrage_telegraph = enrage["telegraph"]
	return def


func phase_count() -> int:
	return telegraph.size()


## 0 before the enrage starts, rising to 1 at the end of its ramp.
func enrage_level(fight_seconds: float) -> float:
	return clampf((fight_seconds - enrage_after) / enrage_ramp, 0.0, 1.0)


## Seconds of rest before the next warning, for a phase after fight_seconds of the fight.
func rest_seconds(phase: int, fight_seconds: float) -> float:
	return lerpf(
		cooldown[phase], minf(enrage_cooldown, cooldown[phase]), enrage_level(fight_seconds)
	)


func warning_seconds(phase: int, fight_seconds: float) -> float:
	var enraged := minf(enrage_telegraph, telegraph[phase])
	return lerpf(telegraph[phase], enraged, enrage_level(fight_seconds))
