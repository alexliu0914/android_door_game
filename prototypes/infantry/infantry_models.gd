extends RefCounted
## The prototype's infantry meshes and what tools/art/build_infantry.py recorded about them:
## the three R1 models of the first round and the R2 models of the second.

const MODEL_DIR := "res://prototypes/infantry/models/"
const STATS_PATH := MODEL_DIR + "infantry_stats.json"
const R1_QUALITIES: Array[String] = ["lite", "standard", "high"]
const R2_VARIANTS: Array[String] = ["lite", "standard", "standard_narrow"]
## R2 joints the vertex shader needs, by their name in the stats file.
const R2_JOINTS: Array[String] = ["waist_y", "hip_y", "knee_y", "shoulder_y", "neck_y"]

var stats: Dictionary = {}
var r1: Array[Mesh] = []
var r2: Dictionary = {}


func _init() -> void:
	stats = read_stats()
	for quality in R1_QUALITIES:
		r1.append(load_mesh("infantry_" + quality))
	for variant in R2_VARIANTS:
		r2[variant] = load_mesh("infantry_r2_" + variant)


static func read_stats() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(STATS_PATH))


## The single mesh of an imported infantry GLB.
static func load_mesh(file_stem: String) -> Mesh:
	var scene: PackedScene = load(MODEL_DIR + file_stem + ".glb")
	var root := scene.instantiate()
	var found := root.find_children("*", "MeshInstance3D", true, false)
	var mesh: Mesh = (found[0] as MeshInstance3D).mesh
	root.free()
	return mesh


## Quality 0 is Lite, anything else Standard: R2 has no High.
func r2_mesh(quality: int, narrow_stripe: bool) -> Mesh:
	if quality == 0:
		return r2["lite"]
	return r2["standard_narrow"] if narrow_stripe else r2["standard"]


func r2_shader_params() -> Dictionary:
	var info: Dictionary = stats["r2"]
	var out := {}
	for key in R2_JOINTS:
		out[key] = info[key]
	var pivot: Array = info["carry_pivot"]
	out["carry_pivot"] = Vector2(pivot[0], pivot[1])
	return out
