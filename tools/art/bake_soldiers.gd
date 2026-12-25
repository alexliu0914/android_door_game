extends SceneTree
## Bakes the approved R5 soldier into the files the game loads (P4-A6.1): tools/art/bake_soldiers.sh.
##
## Art source:  prototypes/infantry/r5/models/infantry_r5_<lod>.glb and its three PNG textures,
##              which tools/art/r5/game/build_game.py makes from code (D34 froze the look).
## Game files:  assets/infantry/r5/models/soldier_<lod>.res, animations/soldier_<lod>_bones.res
##              and textures/soldier_<lod>_<map>.png (copied by the shell script).
## The maths is the prototype's own bank, so what the game plays is what was accepted on the phone.

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const SOURCE := "res://prototypes/infantry/r5/models/infantry_r5_%s.glb"
const OUT := "res://assets/infantry/r5/"
const LODS: Array[String] = ["standard", "lite"]
## The bank's clip names in the order of SoldierModel.Clip.
const CLIPS: Array[String] = [
	"Idle",
	"Run",
	"Shoot",
	"RunShoot",
	"Hit",
	"Defeat",
	"Aim",
	"AimKick",
	"RunAim",
	"RunAimKick",
]


func _initialize() -> void:
	for lod in LODS:
		if not _bake(lod):
			quit(1)
			return
	quit(0)


func _bake(lod: String) -> bool:
	var source := SOURCE % lod
	var bank := Bank.new()
	bank.setup(source)
	if not bank.is_ok():
		printerr("bake_soldiers: %s: %s" % [source, ", ".join(bank.problems)])
		return false
	var model := make(bank)
	model.source_sha = FileAccess.get_sha256(source)
	for map: String in ["base", "normal", "orm"]:
		var texture := load(OUT + "textures/soldier_%s_%s.png" % [lod, map]) as Texture2D
		if texture == null:
			printerr("bake_soldiers: texture %s of %s is not imported" % [map, lod])
			return false
		model.set(map + "_map", texture)
	var bones_path := OUT + "animations/soldier_%s_bones.res" % lod
	var err := ResourceSaver.save(model.bones, bones_path, ResourceSaver.FLAG_COMPRESS)
	model.bones = ResourceLoader.load(bones_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	var path := OUT + "models/soldier_%s.res" % lod
	if err == OK:
		err = ResourceSaver.save(model, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		printerr("bake_soldiers: cannot write %s: %s" % [path, error_string(err)])
		return false
	print(
		"%s: %d triangles, %d vertices, %d rows" % [path, bank.triangles, bank.vertices, bank.rows]
	)
	return true


## Everything but the textures, from a bank that has read the model.
static func make(bank: Bank) -> SoldierModel:
	var model := SoldierModel.new()
	model.mesh = bank.mesh
	model.bones = bank.texture
	for clip in CLIPS:
		var info: Dictionary = bank.clips[clip]
		model.clip_row.append(info["row"])
		model.clip_frames.append(info["frames"])
		for frame in int(info["frames"]) + 1:
			model.muzzles.append(bank.muzzle(clip, frame))
	model.hide_at = bank.hide_at.duplicate()
	model.hide_at.resize(SoldierModel.MAX_HIDEABLE)
	model.hide_column = bank.columns.size() * Bank.TEXELS_PER_BONE
	model.leg_mask = bank.leg_mask
	model.head_bone = bank.columns["head"]
	model.triangles = bank.triangles
	model.vertices = bank.vertices
	return model
