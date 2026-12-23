extends SceneTree
## Measures what the P4-A6.0 prototype (R1 and R2) costs to draw, one case after another:
##
##   godot --path . -s prototypes/infantry/perf_cli.gd -- [--frames 240] [--out perf.json]
##
## Needs a real GL context. On Xvfb the renderer is Mesa's software rasteriser, so the frame
## times only rank the cases against each other; they are not phone numbers. Triangle and draw
## call counts are the engine's own and do not depend on the machine.

const PREVIEW := "res://prototypes/infantry/infantry_preview.tscn"
const WARMUP_FRAMES := 40
const R2 := 0
const R1 := 1
const BLOCK := 2
## name, model, quality (0 Lite, 1 Standard), soldiers, vertex animation, lighting (0 A, 1 B,
## 2 C), contact shadow, model scale
const CASES: Array[Array] = [
	["empty scene", R2, 1, 0, true, 0, false, 1.0],
	["v0.1.7 block x300", BLOCK, 1, 300, true, 0, false, 1.0],
	["R1 lite x300", R1, 0, 300, true, 0, false, 1.0],
	["R1 standard x300", R1, 1, 300, true, 0, false, 1.0],
	["R2 lite x300", R2, 0, 300, true, 0, false, 1.0],
	["R2 standard x300", R2, 1, 300, true, 0, false, 1.0],
	["R2 standard x300, animation off", R2, 1, 300, false, 0, false, 1.0],
	["R2 standard x300, contact shadow", R2, 1, 300, true, 0, true, 1.0],
	["R2 standard x300, lighting B", R2, 1, 300, true, 1, false, 1.0],
	["R2 standard x300, lighting C", R2, 1, 300, true, 2, true, 1.0],
	["R2 standard x300, C, scale 0.85", R2, 1, 300, true, 2, true, 0.85],
	["R2 lite x300, C, scale 0.85", R2, 0, 300, true, 2, true, 0.85],
	# The same case as above once more: how far two runs of one case differ is the noise floor.
	["R2 standard x300 (repeat)", R2, 1, 300, true, 0, false, 1.0],
]

var _frames: int = 240
var _out: String = ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size() - 1:
		if args[i] == "--frames":
			_frames = int(args[i + 1])
		elif args[i] == "--out":
			_out = args[i + 1]
	var packed: PackedScene = load(PREVIEW)
	var preview := packed.instantiate()
	root.add_child(preview)
	_run.call_deferred(preview)


func _run(preview: Node) -> void:
	await process_frame
	preview.call("set_ui_visible", false)
	var stage: Node = preview.call("stage")
	var viewport_rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)
	var results: Array[Dictionary] = []
	for case in CASES:
		stage.set("model", case[1])
		stage.call("set_quality", case[2])
		stage.call("set_count", case[3])
		stage.call("set_animated", case[4])
		stage.call("set_lighting", case[5])
		stage.set("shadow", case[6])
		stage.set("model_scale", case[7])
		stage.set("anim", 3)
		stage.call("snap")
		for i in WARMUP_FRAMES:
			await process_frame
		var result := await _measure(stage, viewport_rid)
		result["case"] = case[0]
		var mesh: Mesh = stage.call("current_mesh")
		result["model_triangles"] = mesh.get_faces().size() / 3
		result["model_vertices"] = mesh.surface_get_array_len(0)
		results.append(result)
		_print_case(result)
	var report := {
		"measured_at_utc": Time.get_datetime_string_from_system(true),
		"warmup_frames": WARMUP_FRAMES,
		"cpu": OS.get_processor_name(),
		"cpu_threads": OS.get_processor_count(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"resolution": [root.size.x, root.size.y],
		"frames": _frames,
		"cases": results,
	}
	if not _out.is_empty():
		var file := FileAccess.open(_out, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t") + "\n")
	quit()


func _print_case(result: Dictionary) -> void:
	var timing := (
		"%-34s frame ms p50 %6.2f p95 %6.2f p99 %6.2f  %5.1f fps"
		% [
			result["case"],
			result["frame_ms_median"],
			result["frame_ms_p95"],
			result["frame_ms_p99"],
			result["fps"],
		]
	)
	var drawn := (
		"  fill %4d us  draws %d  tris %d"
		% [result["fill_usec_median"], result["draw_calls"], result["primitives"]]
	)
	print(timing + drawn)


func _measure(stage: Node, viewport_rid: RID) -> Dictionary:
	var frame_ms := PackedFloat64Array()
	var fill := PackedFloat64Array()
	var cpu := 0.0
	var gpu := 0.0
	var last := Time.get_ticks_usec()
	for i in _frames:
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append((now - last) / 1000.0)
		last = now
		fill.append(float(stage.get("fill_usec")))
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
	var frame_stats := TimingStats.summarize(frame_ms)
	var sorted := frame_ms.duplicate()
	sorted.sort()
	frame_stats["p99"] = TimingStats.percentile(sorted, 0.99)
	return {
		"frame_ms_median": frame_stats["median"],
		"frame_ms_p95": frame_stats["p95"],
		"frame_ms_p99": frame_stats["p99"],
		"fps": 1000.0 / maxf(frame_stats["median"], 0.001),
		"fill_usec_median": int(TimingStats.summarize(fill)["median"]),
		"render_cpu_ms": cpu / _frames,
		"render_gpu_ms": gpu / _frames,
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"buffer_mem_bytes": int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)),
		"video_mem_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
	}
