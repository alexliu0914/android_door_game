extends RefCounted
## What the performance tests measure, as plain lists, and what a stage must be set to for each.

enum Kind { CASES, COMPARE, SOAK }

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")

const FULL := 300
const SOAK_ROWS := 10
const TITLES: Array[String] = ["效能測試", "動畫與環境對照", "五分鐘耐久"]


static func title(kind: Kind) -> String:
	return TITLES[kind]


## One entry per row of the result table.
static func of(kind: Kind) -> Array[Dictionary]:
	match kind:
		Kind.COMPARE:
			return _compare()
		Kind.SOAK:
			return _soak()
	return _eight()


## Puts the stage where the entry wants it. Its model must be there.
static func apply(entry: Dictionary, stage: Stage) -> void:
	stage.view = Stage.View.GAME
	stage.volleys = false
	stage.troops.in_step = false
	stage.bullets_on = true
	stage.animated = entry["animated"]
	stage.between_frames = true
	stage.normal_map = true
	stage.half_textures = false
	stage.troops.shadow = true
	stage.acts.warnings_on = true
	stage.set_model(entry["model"])
	stage.set_env(entry["env"])
	stage.plan.pitch = 38.0
	stage.plan.factor = 1.20
	stage.set_spread(Rules.C4_SPREAD)
	stage.set_mode(entry["mode"])
	stage.set_anim(Troops.Anim.RUN_SHOOT)
	stage.restart(FULL)
	stage.set_count(entry["count"])
	stage.sway = true
	if entry["busy"]:
		stage.acts.start_busy()


static func _eight() -> Array[Dictionary]:
	var r2 := Models.Model.R2
	var lite := Models.Model.LITE
	var standard := Models.Model.STANDARD
	var out: Array[Dictionary] = [
		_entry("R2 Standard 300 全數", r2, Rules.Mode.BASELINE),
		_entry("R5 Lite 300 全數", lite, Rules.Mode.BASELINE),
		_entry("R5 Standard 300 全數", standard, Rules.Mode.BASELINE),
		_entry("R5 Lite C2（畫 150）", lite, Rules.Mode.C2),
		_entry("R5 Standard C2（畫 150）", standard, Rules.Mode.C2),
		_entry("R5 Lite C4（畫 150）", lite, Rules.Mode.C4),
		_entry("R5 Standard C4（畫 150）", standard, Rules.Mode.C4),
		_heaviest("最重：海島＋300 全數＋陰影＋預警"),
	]
	return out


static func _compare() -> Array[Dictionary]:
	var standard := Models.Model.STANDARD
	var still := _entry("Standard 300 動畫關", standard, Rules.Mode.BASELINE)
	still["animated"] = false
	var lane := _entry("只有正式跑道（0 人）", standard, Rules.Mode.BASELINE)
	lane["count"] = 0
	var island := _entry("只有海島跑道（0 人）", standard, Rules.Mode.BASELINE)
	island["count"] = 0
	island["env"] = Stage.Env.ISLAND
	var crowd := _entry("海島＋Standard 300", standard, Rules.Mode.BASELINE)
	crowd["env"] = Stage.Env.ISLAND
	var out: Array[Dictionary] = [
		_entry("Standard 300 動畫開", standard, Rules.Mode.BASELINE), still, lane, island, crowd
	]
	return out


static func _soak() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in SOAK_ROWS:
		var row := _heaviest("第 %d:%02d – %d:%02d 分" % _span(k))
		# The army goes on without a break; only the first row warms up.
		row["goes_on"] = k > 0
		out.append(row)
	return out


static func _span(k: int) -> Array[int]:
	var from := k * 30
	var to := from + 30
	return [from / 60, from % 60, to / 60, to % 60]


static func _entry(title_text: String, model: Models.Model, mode: Rules.Mode) -> Dictionary:
	return {
		"name": title_text,
		"model": model,
		"mode": mode,
		"count": FULL,
		"env": Stage.Env.LANE,
		"animated": true,
		"busy": false,
		"goes_on": false,
	}


static func _heaviest(title_text: String) -> Dictionary:
	var out := _entry(title_text, Models.Model.STANDARD, Rules.Mode.BASELINE)
	out["env"] = Stage.Env.ISLAND
	out["busy"] = true
	return out
