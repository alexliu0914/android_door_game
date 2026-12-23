extends SceneTree
## Plays one capture for films.py and saves its frames. Replaces r5_capture_cli.gd there, because
## the films need two things it has not: several events on one running army, and the numbers behind
## every frame for the labels. The preview is set up by the same r5_capture_args.gd.
## Argument: a JSON file with name, size, args (of r5_capture_args.gd), events and frames.

const Args := preload("res://prototypes/infantry/r5/r5_capture_args.gd")
const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")
var stage: Args.Stage


func _initialize() -> void:
	var all := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(all[0]))
	var args := Args.new()
	var fault := args.read(PackedStringArray(job["args"]))
	if not fault.is_empty():
		push_error(fault)
		quit(2)
		return
	root.size = Vector2i(int(job["size"][0]), int(job["size"][1]))
	seed(args.rng_seed)
	var preview := (
		(load("res://prototypes/infantry/r5/r5_preview.tscn") as PackedScene).instantiate()
	)
	preview.set("manual", true)
	root.add_child(preview)
	_run.call_deferred(preview, args, job)


func _run(preview: Node, args: Args, job: Dictionary) -> void:
	await process_frame
	await process_frame
	var fault := args.apply(preview)
	if not fault.is_empty():
		push_error(fault)
		quit(2)
		return
	stage = preview.call("stage")
	RenderingServer.render_loop_enabled = false
	if job.has("cost"):
		await _cost(args.out)
		quit()
		return
	var step := 1.0 / args.fps
	for i in args.warm:
		stage.step(step)
		await process_frame
	if not args.scenario.is_empty():
		stage.play(args.scenario, args.live, int(args.numbers.get("count", 0)))
	var events: Array = job["events"]
	var next := 0
	var rows: Array[Dictionary] = []
	for i in args.frames:
		while next < events.size() and float(events[next][0]) <= i * step:
			_do(events[next])
			next += 1
		stage.orbit.x += args.spin * step
		stage.step(step)
		await process_frame
		var path := "%s/%05d.jpg" % [args.out, i]
		# A capture that was cut short plays again from the start but draws only what is missing.
		if not FileAccess.file_exists(path):
			RenderingServer.force_draw(false)
			root.get_texture().get_image().save_jpg(path, 0.95)
		rows.append(_facts())
	var file := FileAccess.open(args.out + "/facts.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(rows))
	file.close()
	quit()


func _do(event: Array) -> void:
	var n := int(event[2]) if typeof(event[2]) == TYPE_FLOAT else 0
	match event[1]:
		"add":
			stage.army.add(n)
		"front":
			stage.lose(n)
		"scatter":
			stage.army.real.pick_scattered(n)
			stage.army.bury()
		"reserve":
			stage.army.set_reserve(n)
		"steer":
			stage.army.target_x = event[2]
		"play":
			stage.play(StringName(event[2]), true)
		"busy":
			stage.acts.start_busy()


func _facts() -> Dictionary:
	var plan := stage.plan.plan
	var real := stage.army.real_count()
	return {
		"real": real,
		"figures": stage.army.frame.figure_count,
		"fallen": stage.troops.fallen,
		"wish": plan.requested,
		"applied": plan.applied,
		"most": plan.reachable,
		"pitch": plan.pitch,
		"pixels": stage.plan.soldier_pixels(plan, maxi(real, 1)),
		"error": [stage.overlay.error.x, stage.overlay.error.y],
		"squad_x": stage.army.frame.squad_x,
	}


func _cost(out: String) -> void:
	var rows: Array[Dictionary] = []
	for kind: Cases.Kind in [Cases.Kind.CASES, Cases.Kind.COMPARE]:
		for entry in Cases.of(kind):
			rows.append(await _cost_of(entry, kind))
	var file := FileAccess.open(out + "/cost.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(rows, "  "))
	file.close()


func _cost_of(entry: Dictionary, kind: int) -> Dictionary:
	Cases.apply(entry, stage)
	var script := PackedFloat64Array()
	for i in 180:
		stage.step(1.0 / 60.0)
		await process_frame
		if i >= 60:
			script.append(stage.step_usec / 1000.0)
	root.msaa_3d = Viewport.MSAA_DISABLED
	var plain := await _draw_ms()
	root.msaa_3d = Viewport.MSAA_2X
	var smooth := await _draw_ms()
	script.sort()
	var seen := Stats.drawn(root)
	var troops := stage.troops
	var mesh := troops.r2().multimesh.mesh as ArrayMesh
	var faces := mesh.surface_get_array_index_len(0) / 3
	var corners := mesh.surface_get_array_len(0)
	if troops.shows_r5():
		faces = troops.r5().stats()["triangles"]
		corners = troops.r5().stats()["vertices"]
	return {
		"test": kind,
		"name": entry["name"],
		"real": stage.army.real_count(),
		"figures": stage.army.frame.figure_count,
		"draw_calls": seen.x,
		"triangles": seen.y,
		"soldier_triangles": faces * troops.drawn,
		"soldier_vertices": corners * troops.drawn,
		"script_ms": script[script.size() / 2],
		"script_ms_p95": script[int(script.size() * 0.95)],
		"software_draw_ms": plain,
		"software_draw_ms_msaa_2x": smooth,
	}


## Milliseconds for one whole picture, the median of seven.
func _draw_ms() -> float:
	var times := PackedFloat64Array()
	for i in 9:
		stage.step(1.0 / 60.0)
		await process_frame
		var from := Time.get_ticks_usec()
		RenderingServer.force_draw(false)
		# Reading one picture back waits for the renderer to finish.
		root.get_texture().get_image()
		if i >= 2:
			times.append((Time.get_ticks_usec() - from) / 1000.0)
	times.sort()
	return times[times.size() / 2]
