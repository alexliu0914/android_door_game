extends RefCounted
## The arguments of r5_capture_cli.gd: reads them, says what is wrong with them, and sets the
## preview accordingly.

const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Scenarios := preload("res://prototypes/infantry/r5/r5_scenarios.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")

const USAGE := """usage: -- --out <dir> [options]
  --name <prefix>        file name before _00001.png (default frame)
  --model r2|lite|standard        --models <res:// folder with the R5 GLBs>
  --mode baseline|c2|c4           --count <0..300>
  --clip Idle|Run|Shoot|RunShoot|Hit|Defeat
  --authored <clip>      play a clip of the GLB as it was authored (Shoot, RunShoot, Aim ...)
  --env lane|island               --view game|front|side|back|orbit
  --orbit <yaw,metres,height>     close-up camera, yaw 0 looks at the face; sets --view orbit
  --spin <degrees a second>       --size <width>x<height>
  --pitch <degrees> --factor <1.0..1.3> --spread <1.0..1.15>       the C4 camera
  --step-rate <factor>            --volleys (everybody shoots together)
  --scenario <id of r5_scenarios.gd> [--live]       with its own army unless --count is given
  --busy                 boss, robots and gate without end
  --frames <n> --every <n> --warm <n frames before the first picture> --fps <30|60> --seed <n>
  --no-shadow --no-bullets --no-animation --no-normal-map --half-textures --msaa <0|2|4> (default 0)
  --overlay --hud --menu <0..5>   panels are hidden unless asked for"""
const MODEL_NAMES: Array[String] = ["r2", "lite", "standard"]
const MODE_NAMES: Array[String] = ["baseline", "c2", "c4"]
const CLIP_NAMES: Array[String] = ["Idle", "Run", "Shoot", "RunShoot", "Hit", "Defeat"]
const ENV_NAMES: Array[String] = ["lane", "island"]
const VIEW_NAMES: Array[String] = ["game", "front", "side", "back", "orbit"]
const FLAGS: Array[String] = [
	"volleys",
	"live",
	"busy",
	"no-shadow",
	"no-bullets",
	"no-animation",
	"no-normal-map",
	"half-textures",
	"overlay",
	"hud",
]
const NUMBERS: Array[String] = [
	"count",
	"spin",
	"pitch",
	"factor",
	"spread",
	"step-rate",
	"frames",
	"every",
	"warm",
	"fps",
	"seed",
	"msaa",
	"menu",
]
const CHOICES := {
	"model": MODEL_NAMES,
	"mode": MODE_NAMES,
	"clip": CLIP_NAMES,
	"env": ENV_NAMES,
	"view": VIEW_NAMES,
}

var out: String = ""
var title: String = "frame"
var models: String = Models.FOLDER
var scenario: StringName = &""
var authored: String = ""
var size := Vector2i.ZERO
var orbit := Vector3(180.0, 2.5, 1.7)
var flags: PackedStringArray = []
var live: bool = false
var count: int = 30
var frames: int = 1
var every: int = 1
var warm: int = 60
var fps: int = 30
var rng_seed: int = 1
var spin: float = 0.0
## What was given of CHOICES, as an index into its names, and of NUMBERS.
var chosen: Dictionary = {}
var numbers: Dictionary = {}


## Empty when everything is understood, otherwise what is not.
func read(args: PackedStringArray) -> String:
	var fault := ""
	var i := 0
	while i < args.size() and fault.is_empty():
		var key := args[i].trim_prefix("--")
		if not args[i].begins_with("--"):
			fault = "unexpected %s" % args[i]
		elif key in FLAGS:
			flags.append(key)
			i += 1
		elif i + 1 >= args.size():
			fault = "--%s needs a value" % key
		else:
			fault = _take(key, args[i + 1])
			i += 2
	if not fault.is_empty():
		return fault
	_spread_numbers()
	if out.is_empty():
		return "--out is missing"
	if fps != 30 and fps != 60:
		return "--fps must be 30 or 60"
	if frames < 1 or every < 1 or count < 0 or count > Rules.CAPACITY:
		return "--frames, --every or --count is out of range"
	return ""


## Sets the preview. Returns what is missing, or nothing.
func apply(preview: Node) -> String:
	var stage: Stage = preview.call("stage")
	var model: Models.Model = chosen.get("model", stage.model)
	if not stage.set_model(model):
		return stage.models.problem(model)
	stage.set_env(chosen.get("env", Stage.Env.ISLAND))
	stage.plan.pitch = numbers.get("pitch", stage.plan.pitch)
	stage.plan.factor = numbers.get("factor", stage.plan.factor)
	stage.set_spread(numbers.get("spread", stage.plan.spread_at_30))
	stage.set_mode(chosen.get("mode", Rules.Mode.C4))
	stage.set_anim(chosen.get("clip", Troops.Anim.RUN_SHOOT))
	stage.troops.authored = authored
	stage.troops.step_rate = numbers.get("step-rate", stage.troops.step_rate)
	stage.view = chosen.get("view", Stage.View.GAME)
	stage.orbit = orbit
	stage.bullets_on = not flags.has("no-bullets")
	stage.troops.shadow = not flags.has("no-shadow")
	stage.animated = not flags.has("no-animation")
	stage.normal_map = not flags.has("no-normal-map")
	stage.half_textures = flags.has("half-textures")
	stage.set_effects()
	stage.overlay.visible = flags.has("overlay")
	stage.set_volleys(flags.has("volleys"))
	stage.restart(maxi(count, 1))
	stage.set_count(count)
	if flags.has("busy"):
		stage.acts.start_busy()
	var levels := {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X}
	preview.get_viewport().msaa_3d = levels.get(int(numbers.get("msaa", 0)), 0)
	preview.call("set_ui_visible", flags.has("hud") or numbers.has("menu"))
	preview.call("show_hud", flags.has("hud"))
	if numbers.has("menu"):
		preview.call("open_menu", true)
		var menu: Node = preview.call("menu")
		menu.call("open_tab", int(numbers["menu"]))
		preview.call("open_menu", true)
	return ""


func _take(key: String, value: String) -> String:
	if CHOICES.has(key):
		var names: Array = CHOICES[key]
		chosen[key] = names.find(value)
		return "" if names.has(value) else "--%s: one of %s" % [key, ", ".join(names)]
	if key in NUMBERS:
		numbers[key] = value.to_float()
		return "" if value.is_valid_float() else "--%s needs a number, not %s" % [key, value]
	return _take_text(key, value)


func _take_text(key: String, value: String) -> String:
	var fault := ""
	match key:
		"out":
			out = value
		"name":
			title = value
		"models":
			models = value
		"authored":
			authored = value
		"scenario":
			scenario = StringName(value)
			if not Scenarios.IDS.has(scenario):
				fault = "--scenario: one of %s" % ", ".join(Scenarios.IDS)
		"size":
			var parts := value.split_floats("x")
			if parts.size() != 2 or parts[0] < 1.0 or parts[1] < 1.0:
				fault = "--size needs <width>x<height>"
			else:
				size = Vector2i(int(parts[0]), int(parts[1]))
		"orbit":
			var parts := value.split_floats(",")
			if parts.size() != 3:
				fault = "--orbit needs yaw,metres,height"
			else:
				orbit = Vector3(parts[0], parts[1], parts[2])
			chosen["view"] = Stage.View.ORBIT
		_:
			fault = "unknown --%s" % key
	return fault


func _spread_numbers() -> void:
	count = int(numbers.get("count", count))
	frames = int(numbers.get("frames", frames))
	every = int(numbers.get("every", every))
	warm = int(numbers.get("warm", warm))
	fps = int(numbers.get("fps", fps))
	rng_seed = int(numbers.get("seed", rng_seed))
	spin = numbers.get("spin", spin)
	live = flags.has("live")
