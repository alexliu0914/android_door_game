extends RefCounted
## The soldiers the R5 preview can show, loaded when first asked for: R2 Standard of the second
## art round and the two R5 levels of detail. An R5 file that is missing or broken is a normal
## state here: has() says so, problem() says it in words, and R2 always works.

enum Model { R2, LITE, STANDARD }

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Old := preload("res://prototypes/infantry/infantry_models.gd")
const FOLDER := "res://prototypes/infantry/r5/models/"
const FILES: Array[String] = ["", "infantry_r5_lite.glb", "infantry_r5_standard.glb"]
const LABELS: Array[String] = ["R2 Standard", "R5 Lite", "R5 Standard"]

## Where the R5 files are looked for. Tests and drafts point it elsewhere.
static var folder: String = FOLDER

var old: Old

var _banks: Dictionary = {}
var _problems: Dictionary = {}
## Per model: clip -> the gun's mouth in every frame, so a volley of 300 costs 300 lookups.
var _muzzles: Dictionary = {}


func _init() -> void:
	old = Old.new()


func has(model: Model) -> bool:
	return model == Model.R2 or bank(model) != null


## Null for R2 and for a model that cannot be used.
func bank(model: Model) -> Bank:
	if model == Model.R2:
		return null
	if not _banks.has(model):
		_banks[model] = _load(model)
	return _banks[model]


## Why the model cannot be used, for the screen; empty when it can.
func problem(model: Model) -> String:
	bank(model)
	return _problems.get(model, "")


## The model for the start: Lite, which an army on the phone cannot be told from Standard.
func first_choice() -> Model:
	for model: Model in [Model.LITE, Model.STANDARD]:
		if has(model):
			return model
	return Model.R2


## The gun's mouth for a soldier standing on the origin, by whole frames of the clip.
func muzzles(model: Model, clip: String) -> PackedVector3Array:
	var tables: Dictionary = _muzzles.get(model, {})
	return tables.get(clip, PackedVector3Array())


func _load(model: Model) -> Bank:
	var file := FILES[model]
	var path := folder.path_join(file)
	if not ResourceLoader.exists(path):
		_problems[model] = "缺少 %s 的模型檔 %s，先顯示 R2。" % [LABELS[model], file]
		return null
	var made := Bank.new()
	made.setup(path)
	return made if adopt(model, made) else null


## Takes a bank for a model, wherever it came from. False if there is not enough to draw.
func adopt(model: Model, made: Bank) -> bool:
	# Smaller faults are in the error log already; without these there is nothing to draw.
	if made.mesh == null or made.texture == null or made.clips.size() < Bank.CLIPS.size():
		_problems[model] = "%s 的模型檔 %s 內容不完整，先顯示 R2。" % [LABELS[model], FILES[model]]
		return false
	var tables := {}
	for clip: String in made.clips:
		var points := PackedVector3Array()
		for frame in int(made.clips[clip]["frames"]) + 1:
			points.append(made.muzzle(clip, frame))
		tables[clip] = points
	_muzzles[model] = tables
	_banks[model] = made
	_problems.erase(model)
	return true
