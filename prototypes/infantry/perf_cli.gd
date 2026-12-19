extends SceneTree
## Measures what the P4-A6.0 prototype costs to draw, one case after another:
##
##   godot --path . -s prototypes/infantry/perf_cli.gd -- [--frames 240] [--out perf.json]
##
## Needs a real GL context. On Xvfb the renderer is Mesa's software rasteriser, so the frame
## times only rank the cases against each other; they are not phone numbers. Triangle and draw
## call counts are the engine's own and do not depend on the machine.

const PREVIEW := "res://prototypes/infantry/infantry_preview.tscn"
const WARMUP_FRAMES := 40
## name, model (0 new, 1 old), quality, soldiers, vertex animation, contact shadow
const CASES: Array[Array] = [
	["empty scene", 0, 1, 0, true, false],
	["v0.1.7 block x300", 1, 1, 300, true, false],
	["lite x300", 0, 0, 300, true, false],
	["standard x300", 0, 1, 300, true, false],
	["high x300", 0, 2, 300, true, false],
	["standard x300, animation off", 0, 1, 300, false, false],
	["standard x300, contact shadow", 0, 1, 300, true, true],
	["standard x150", 0, 1, 150, true, false],
	["standard x30", 0, 1, 30, true, false],
	# The same case as above once more: how far two runs of one case differ is the noise floor.
	["standard x300 (repeat)", 0, 1, 300, true, false],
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
		stage.set("shadow", case[5])
		stage.set("anim", 3)
		stage.call("snap")
		for i in WARMUP_FRAMES:
			await process_frame
		var result := await _measure(stage, viewport_rid)
		result["case"] = case[0]
		results.append(result)
		print(
			(
				(
					"%-32s frame %6.2f ms (p95 %6.2f)  render cpu %5.2f gpu %5.2f  fill %4d us"
					% [
						case[0],
						result["frame_ms_median"],
						result["frame_ms_p95"],
						result["render_cpu_ms"],
						result["render_gpu_ms"],
						result["fill_usec_median"],
					]
				)
				+ "  draws %d  tris %d" % [result["draw_calls"], result["primitives"]]
			)
		)
	var report := {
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
	return {
		"frame_ms_median": frame_stats["median"],
		"frame_ms_p95": frame_stats["p95"],
		"fill_usec_median": int(TimingStats.summarize(fill)["median"]),
		"render_cpu_ms": cpu / _frames,
		"render_gpu_ms": gpu / _frames,
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"buffer_mem_bytes": int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)),
		"video_mem_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
	}
