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
## Seconds of rest before the very first warning (D24); later rests follow the phase cooldown.
var first_cooldown: float
## Width the warned strip widens to over the enrage ramp; at the lane's width no dodge is left,
## so a small army cannot outlast the boss by dodging forever. 0 keeps the phase widths.
var enrage_strip_width: float = 0.0
## Share of the field a charge takes once fully enraged; so a weak army that cannot kill the boss
## falls in a few charges instead of a minute of refills. 0 keeps the phase ratios.
var enrage_hit_ratio: float = 0.0
var enrage_after: float
var enrage_ramp: float
var enrage_cooldown: float
var enrage_telegraph: float
## Seconds the boss stands after a charge before it walks off (P4-A); per phase.
var recover := PackedFloat32Array()

## Approach and strafe (P4-A, ARCHITECTURE.md 4.13). Without them the boss stays at home_z.
var has_motion: bool = false
## Closest the boss's front comes to the army's front between attacks.
var near_gap: float = 0.0
## Each walk closes the gap by a step in [step_min, step_max]; after an attack the gap reopens to
## [retreat_min, retreat_max], a middle distance rather than home.
var step_min: float = 0.0
var step_max: float = 0.0
var retreat_min: float = 0.0
var retreat_max: float = 0.0
var strafe_min_move: float = 0.0
var strafe_accel: float = 1.0
var hold_min: float = 0.0
var hold_max: float = 0.0
var approach_speed := PackedFloat32Array()
var strafe_speed := PackedFloat32Array()
## Tracking (P4-A2): each leg heads for the squad's x plus an offset in [-track_offset,
## track_offset] drawn per leg, and while walking re-aims at the squad once it has drifted more than
## track_deadband from the goal, at most every retarget_min seconds, so it neither jitters nor
## locks on exactly. Without it the boss picks random places across the lane (P4-A).
var has_track: bool = false
var track_offset: float = 0.0
var track_deadband: float = 0.0
var retarget_min: float = 0.0

## The leap onto a warned circle (P4-A). Without it the boss only charges.
var has_jump: bool = false
## How far behind the army's front the circle is centred.
var jump_reach: float = 0.0
var jump_telegraph := PackedFloat32Array()
var jump_radius := PackedFloat32Array()
var jump_hit_ratio := PackedFloat32Array()
var jump_airtime := PackedFloat32Array()
var jump_recover := PackedFloat32Array()

## The ground smash (P4-A2): only when the boss's front is within smash_max_gap of the army's
## front. A rectangle smash_width wide reaching smash_depth from the boss's front towards the army.
var has_smash: bool = false
var smash_max_gap: float = 0.0
var smash_telegraph := PackedFloat32Array()
var smash_width := PackedFloat32Array()
var smash_depth := PackedFloat32Array()
var smash_hit_ratio := PackedFloat32Array()
var smash_recover := PackedFloat32Array()

## Per-phase weights of the attack draw (P4-A2), indexed by BossAttack.Kind; 1 each when absent.
var choice_weights: Array[PackedFloat32Array] = []

## Dodge feedback (P4-A2, BossDodge): the squad must have moved at least dodge_min_move between
## the warning and the landing, and a partial dodge keeps at most dodge_partial_share of the
## losses standing still would have cost.
var dodge_min_move: float = 0.5
var dodge_partial_share: float = 0.5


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
		def.recover.append(phase.get("recover", 0.0))
	def.first_cooldown = d.get("first_cooldown", def.cooldown[0])
	var enrage := d["enrage"] as Dictionary
	def.enrage_strip_width = enrage.get("strip_width", 0.0)
	def.enrage_hit_ratio = enrage.get("hit_ratio", 0.0)
	def.enrage_after = enrage["after"]
	def.enrage_ramp = enrage["ramp"]
	def.enrage_cooldown = enrage["cooldown"]
	def.enrage_telegraph = enrage["telegraph"]
	if d.has("motion"):
		_read_motion(def, d["motion"])
	if d.has("jump"):
		_read_jump(def, d["jump"])
	if d.has("smash"):
		_read_smash(def, d["smash"])
	for weights: Dictionary in d.get("choice", []):
		def.choice_weights.append(
			PackedFloat32Array([weights["charge"], weights["jump"], weights["smash"]])
		)
	var dodge := d.get("dodge", {}) as Dictionary
	def.dodge_min_move = dodge.get("min_move", def.dodge_min_move)
	def.dodge_partial_share = dodge.get("partial_share", def.dodge_partial_share)
	return def


static func _read_motion(def: BossDef, m: Dictionary) -> void:
	def.has_motion = true
	def.near_gap = m["near_gap"]
	def.step_min = m["step_min"]
	def.step_max = m["step_max"]
	def.retreat_min = m["retreat_min"]
	def.retreat_max = m["retreat_max"]
	def.strafe_min_move = m["strafe_min_move"]
	def.strafe_accel = m["strafe_accel"]
	def.hold_min = m["hold_min"]
	def.hold_max = m["hold_max"]
	for phase: Dictionary in m["phases"]:
		def.approach_speed.append(phase["approach_speed"])
		def.strafe_speed.append(phase["strafe_speed"])
	if m.has("track"):
		var t := m["track"] as Dictionary
		def.has_track = true
		def.track_offset = t["offset"]
		def.track_deadband = t["deadband"]
		def.retarget_min = t["retarget_min"]


static func _read_jump(def: BossDef, j: Dictionary) -> void:
	def.has_jump = true
	def.jump_reach = j["reach"]
	for phase: Dictionary in j["phases"]:
		def.jump_telegraph.append(phase["telegraph"])
		def.jump_radius.append(phase["radius"])
		def.jump_hit_ratio.append(phase["hit_ratio"])
		def.jump_airtime.append(phase["airtime"])
		def.jump_recover.append(phase["recover"])


static func _read_smash(def: BossDef, j: Dictionary) -> void:
	def.has_smash = true
	def.smash_max_gap = j["max_gap"]
	for phase: Dictionary in j["phases"]:
		def.smash_telegraph.append(phase["telegraph"])
		def.smash_width.append(phase["width"])
		def.smash_depth.append(phase["depth"])
		def.smash_hit_ratio.append(phase["hit_ratio"])
		def.smash_recover.append(phase["recover"])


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


## Width of the strip a warning made now covers: the phase's, widening with the enrage.
func strip_width_at(phase: int, fight_seconds: float) -> float:
	var base := strip_width[phase]
	if enrage_strip_width <= base:
		return base
	return lerpf(base, enrage_strip_width, enrage_level(fight_seconds))


## Share of the field a charge landing now takes: the phase's, rising with the enrage.
func hit_ratio_at(phase: int, fight_seconds: float) -> float:
	var base := hit_ratio[phase]
	if enrage_hit_ratio <= base:
		return base
	return lerpf(base, enrage_hit_ratio, enrage_level(fight_seconds))


func warning_seconds(phase: int, fight_seconds: float) -> float:
	var enraged := minf(enrage_telegraph, telegraph[phase])
	return lerpf(telegraph[phase], enraged, enrage_level(fight_seconds))


## Warning of a jump: the phase's, shrinking with the enrage like a charge's, never below
## enrage_telegraph (>= 0.8 s), so a jump stays dodgeable while the boss speeds up.
func jump_warning_seconds(phase: int, fight_seconds: float) -> float:
	var enraged := minf(enrage_telegraph, jump_telegraph[phase])
	return lerpf(jump_telegraph[phase], enraged, enrage_level(fight_seconds))


## Warning of a smash: shrinks with the enrage like a jump's, never below enrage_telegraph.
func smash_warning_seconds(phase: int, fight_seconds: float) -> float:
	var enraged := minf(enrage_telegraph, smash_telegraph[phase])
	return lerpf(smash_telegraph[phase], enraged, enrage_level(fight_seconds))


## Weight of an attack kind (BossAttack.Kind) in a phase's draw.
func choice_weight(phase: int, kind: int) -> float:
	if choice_weights.is_empty():
		return 1.0
	return choice_weights[mini(phase, choice_weights.size() - 1)][kind]


## Past the enrage ramp: from here on only the lane-wide charge (D25).
func fully_enraged(fight_seconds: float) -> bool:
	return enrage_level(fight_seconds) >= 1.0
