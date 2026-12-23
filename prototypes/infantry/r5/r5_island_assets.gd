extends RefCounted
## The files tools/art/r5/game/island.py wrote for the island lane, loaded once.

const STEM := "res://prototypes/infantry/r5/models/infantry_r5_island"

## Name in the GLB (SegNear, SegFar, Isles, Bot, Boss, Gate) to its mesh.
var meshes: Dictionary[String, Mesh] = {}
var shore: Texture2D
var noise: Texture2D
var clouds: Texture2D
## Metres of land before it repeats.
var length: float
var sea_y: float
## Half the width in metres that the shore map covers.
var shore_half: float
## Cloud strip: width, lowest and highest point, distance.
var cloud_strip: Vector4


func _init() -> void:
	var stats := read_stats()
	length = stats["length"]
	sea_y = stats["sea_y"]
	shore_half = stats["shore_half"]
	var strip: Dictionary = stats["clouds"]
	cloud_strip = Vector4(strip["span"], strip["low"], strip["high"], strip["depth"])
	shore = load(STEM + "_shore.png")
	noise = load(STEM + "_noise.png")
	clouds = load(STEM + "_clouds.png")
	var scene: PackedScene = load(STEM + ".glb")
	var root := scene.instantiate()
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		meshes[String(node.name)] = node.mesh
	root.free()


static func read_stats() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(STEM + "_stats.json"))
