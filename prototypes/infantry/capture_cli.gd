extends SceneTree
## Renders the P4-A6.0 preview to PNG files, one shot or one frame sequence per call:
##
##   godot --path . --fixed-fps 30 -s prototypes/infantry/capture_cli.gd -- \
##       --out <dir> --plan <plan.json>
##
## The plan is a list of steps. Each step sets stage properties ("set"), calls stage methods
## ("call": [[name, args...]]), then either saves one picture ("shot": name) or records
## "frames" frames as <clip>_00001.png .... tools/art/capture_previews.sh writes the plans.
## Needs a real GL context (a display or Xvfb); the pictures are what the engine drew.

const PREVIEW := "res://prototypes/infantry/infantry_preview.tscn"

var _out: String = ""
var _frame: int = 0
var _clip: String = ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var plan_path := ""
	for i in args.size() - 1:
		if args[i] == "--out":
			_out = args[i + 1]
		elif args[i] == "--plan":
			plan_path = args[i + 1]
	var plan: Variant = JSON.parse_string(FileAccess.get_file_as_string(plan_path))
	if _out.is_empty() or not plan is Array:
		push_error("usage: -- --out <dir> --plan <plan.json>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	var packed: PackedScene = load(PREVIEW)
	var preview := packed.instantiate()
	root.add_child(preview)
	_run.call_deferred(preview, plan)


func _run(preview: Node, plan: Array) -> void:
	await process_frame
	preview.call("set_ui_visible", false)
	var stage: Node = preview.call("stage")
	for step: Dictionary in plan:
		_apply(stage, step)
		if step.has("clip"):
			_clip = step["clip"]
			_frame = 0
		if step.get("snap", false):
			stage.call("snap")
		for i in int(step.get("wait", 0)):
			await process_frame
		if step.has("shot"):
			# Two frames: the first draws the new state, the second has it on screen.
			await process_frame
			await process_frame
			_save("%s/%s.png" % [_out, step["shot"]])
		for i in int(step.get("frames", 0)):
			await process_frame
			_frame += 1
			_save("%s/%s_%05d.png" % [_out, _clip, _frame])
	quit()


func _apply(stage: Node, step: Dictionary) -> void:
	var values: Dictionary = step.get("set", {})
	for key: String in values:
		var value: Variant = values[key]
		if value is Array:
			value = Vector3(value[0], value[1], value[2])
		stage.set(key, value)
	for entry: Array in step.get("call", []):
		stage.callv(entry[0], entry.slice(1))


func _save(path: String) -> void:
	var image := root.get_texture().get_image()
	image.save_png(path)
