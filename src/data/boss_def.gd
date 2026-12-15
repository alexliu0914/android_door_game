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
	return def


func phase_count() -> int:
	return telegraph.size()
