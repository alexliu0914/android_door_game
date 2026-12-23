extends SceneTree
## Renders the R5 preview to numbered PNG files at a fixed step, for pictures and films
## (P4-A6.0-R5-3). Needs a real GL context (a display or Xvfb). Example:
##
##   godot --path . --rendering-driver opengl3 --fixed-fps 30 --resolution 1080x2316 \
##       -s prototypes/infantry/r5/r5_capture_cli.gd -- --out build/film --model standard \
##       --mode c4 --count 100 --clip RunShoot --env island --frames 150
##
## Every frame is one step of 1 / fps seconds whatever the machine needs for it. --fixed-fps must
## name the same number, because clip fades and water run on the engine's clock. The arguments are
## read by r5_capture_args.gd, which lists them all.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Args := preload("res://prototypes/infantry/r5/r5_capture_args.gd")


func _initialize() -> void:
	var args := Args.new()
	var fault := args.read(OS.get_cmdline_user_args())
	if fault.is_empty() and DirAccess.make_dir_recursive_absolute(args.out) != OK:
		fault = "cannot create %s" % args.out
	if not fault.is_empty():
		push_error("%s\n%s" % [fault, Args.USAGE])
		quit(2)
		return
	if args.size != Vector2i.ZERO:
		root.size = args.size
	seed(args.rng_seed)
	Args.Models.folder = args.models
	var preview := (load(PREVIEW) as PackedScene).instantiate()
	preview.set("manual", true)
	root.add_child(preview)
	_run.call_deferred(preview, args)


func _run(preview: Node, args: Args) -> void:
	await process_frame
	await process_frame
	var fault := args.apply(preview)
	if not fault.is_empty():
		push_error(fault)
		quit(2)
		return
	var stage: Args.Stage = preview.call("stage")
	var hud: Node = preview.call("hud")
	# Only frames that are kept are drawn: a software renderer takes seconds for one.
	RenderingServer.render_loop_enabled = false
	var step := 1.0 / args.fps
	for i in args.warm:
		stage.step(step)
		await process_frame
	if not args.scenario.is_empty():
		stage.play(args.scenario, args.live, int(args.numbers.get("count", 0)))
	var wrong_clock := absf(root.get_process_delta_time() - step) > 0.0005
	if wrong_clock and args.frames > 1:
		push_warning("run with --fixed-fps %d, or clip fades follow the real clock" % args.fps)
	var saved := 0
	for i in args.frames:
		stage.orbit.x += args.spin * step
		stage.step(step)
		await process_frame
		if i % args.every == 0:
			if preview.call("ui_visible"):
				# What it reads about the picture is that of the last one drawn.
				RenderingServer.force_draw(false)
				hud.call("write")
				(preview.call("menu") as Node).call("refresh")
				await process_frame
			saved += 1
			RenderingServer.force_draw(false)
			_save("%s/%s_%05d.png" % [args.out, args.title, saved])
	print("r5_capture: %d pictures in %s" % [saved, args.out])
	quit()


func _save(path: String) -> void:
	root.get_texture().get_image().save_png(path)
