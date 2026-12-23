extends Node
## Runs a list of r5_perf_cases.gd on the phone without a computer: sets the stage, waits for it
## to settle, times every frame, and hands back a report that is also written to user:// as JSON.
## Nothing caps the frame rate: vertical sync stays on, so the screen's own rate (120 Hz on the
## owner's phone) is the most a case can reach.
## Times are taken from the clock between two frames, not from _process's delta, which the engine
## smooths.

signal progressed
## The report; one of the finished rows after stop(), or an empty dictionary if there are none.
signal finished(report: Dictionary)

const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")
const FOLDER := "user://"
const PROBE_SECONDS := 0.25
## Room for 30 seconds at 165 Hz.
const SAMPLES := 5000

var measure_seconds: float = 20.0
var soak_seconds: float = 30.0
var warm_seconds: float = 3.0
## The last report since the app started, and the file it was written to.
var last_report: Dictionary = {}
var saved_to: String = ""

var _stage: Stage
var _kind: Cases.Kind
var _cases: Array[Dictionary] = []
var _at: int = -1
var _rows: Array[Dictionary] = []
var _stats := Stats.new(SAMPLES)
var _warm: float = 0.0
var _left: float = 0.0
var _last_tick: int = 0
## The app is not on the screen, and the row under way was cut in two by that.
var _away: bool = false
var _interrupted: bool = false
var _since_probe: float = 0.0
var _probe := {}
var _kept := {}


func _ready() -> void:
	set_process(false)


func is_running() -> bool:
	return _at >= 0


func start(kind: Cases.Kind, stage: Stage) -> void:
	_stage = stage
	_kind = kind
	_cases = Cases.of(kind)
	_rows = []
	_away = false
	_interrupted = false
	_keep_choices()
	DisplayServer.screen_set_keep_on(true)
	_at = 0
	# First: with every model missing the run is over before _begin_case() returns.
	set_process(true)
	_begin_case()


## Ends the run early. What was measured completely so far is reported all the same.
func stop() -> void:
	if not is_running():
		return
	var measured := 0
	for row in _rows:
		measured += int(not row["missing"])
	if measured > 0:
		_finish(true)
	else:
		_end({})


## The app leaves the screen: the time until resume() is nobody's frame time.
func pause() -> void:
	_away = true


## The app was away: what the running case measured so far is worthless, so it starts over with a
## warm-up, and its row says so.
func resume() -> void:
	_away = false
	if is_running():
		_interrupted = true
		_begin_case()


## One line for the screen while it runs.
func status() -> String:
	if not is_running():
		return ""
	var what := "暖機" if _warm > 0.0 else "量測"
	return (
		"%s　%d / %d　%s　%s　剩 %d 秒"
		% [
			Cases.title(_kind),
			_at + 1,
			_cases.size(),
			_cases[_at]["name"],
			what,
			ceili(maxf(_warm if _warm > 0.0 else _left, 0.0)),
		]
	)


func _process(_delta: float) -> void:
	if _away:
		return
	var now := Time.get_ticks_usec()
	var ms := (now - _last_tick) / 1000.0
	_last_tick = now
	if _warm > 0.0:
		_warm -= ms / 1000.0
	else:
		_stats.add(ms)
		_left -= ms / 1000.0
		_probe["script_ms"] += _stage.step_usec / 1000.0
	_since_probe += ms / 1000.0
	if _since_probe >= PROBE_SECONDS:
		_since_probe = 0.0
		# Until the warm-up is over the engine may still report the case before.
		if _warm <= 0.0:
			_read_monitors()
		progressed.emit()
	if _left <= 0.0:
		_end_case()


func _begin_case() -> void:
	var entry := _cases[_at]
	_stats.clear()
	_probe = {"draws": 0, "primitives": 0, "drawn": 0, "script_ms": 0.0}
	_left = soak_seconds if _kind == Cases.Kind.SOAK else measure_seconds
	_last_tick = Time.get_ticks_usec()
	_warm = warm_seconds if _interrupted or not entry["goes_on"] else 0.0
	if not _stage.models.has(entry["model"]):
		_rows.append({"name": entry["name"], "missing": true})
		_next_case()
	elif not entry["goes_on"]:
		Cases.apply(entry, _stage)


func _end_case() -> void:
	_read_monitors()
	var row := _stats.summary()
	row["name"] = _cases[_at]["name"]
	row["missing"] = false
	row["interrupted"] = _interrupted
	_interrupted = false
	row["real"] = _stage.army.real_count()
	row["drawn"] = _probe["drawn"]
	row["draws"] = _probe["draws"]
	row["primitives"] = _probe["primitives"]
	row["script_ms"] = _probe["script_ms"] / maxi(_stats.size(), 1)
	row["texture_bytes"] = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
	row["memory_available"] = OS.get_memory_info().get("available", -1)
	row["pass"] = Stats.passes(row)
	_rows.append(row)
	_next_case()


func _next_case() -> void:
	_at += 1
	if _at < _cases.size():
		_begin_case()
	else:
		_finish(false)


func _finish(stopped: bool) -> void:
	var report := _report()
	report["stopped"] = stopped
	report["planned"] = _cases.size()
	last_report = report
	_save(report)
	_end(report)


func _end(report: Dictionary) -> void:
	_at = -1
	set_process(false)
	_restore_choices()
	finished.emit(report)


## Draw calls and triangles change as warnings come and go; the most seen is what counts.
func _read_monitors() -> void:
	var seen := Stats.drawn(get_viewport())
	_probe["draws"] = maxi(_probe["draws"], seen.x)
	_probe["primitives"] = maxi(_probe["primitives"], seen.y)
	_probe["drawn"] = _stage.army.frame.figure_count


func _report() -> Dictionary:
	var size := DisplayServer.window_get_size()
	var hz := DisplayServer.screen_get_refresh_rate()
	return {
		"kind": _kind,
		"title": Cases.title(_kind),
		"at": Time.get_datetime_string_from_system(false, true),
		"version": ProjectSettings.get_setting("application/config/version", ""),
		"device": OS.get_model_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"screen": [size.x, size.y],
		"refresh_hz": hz if hz > 0.0 else -1.0,
		"msaa": get_viewport().msaa_3d,
		"debug_build": OS.is_debug_build(),
		"targets":
		{"mean": Stats.TARGET_MEAN, "lowest": Stats.TARGET_LOWEST, "p95_ms": Stats.TARGET_P95},
		"rows": _rows,
	}


func _save(report: Dictionary) -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "")
	var path := FOLDER.path_join("r5_perf_%s_%s.json" % [Cases.Kind.keys()[_kind], stamp])
	var file := FileAccess.open(path.to_lower(), FileAccess.WRITE)
	if file == null:
		saved_to = ""
		return
	file.store_string(JSON.stringify(report, "\t") + "\n")
	saved_to = path.to_lower()


func _keep_choices() -> void:
	var s := _stage
	_kept = {
		"model": s.model,
		"env": s.env,
		"view": s.view,
		"mode": s.army.mode(),
		"pitch": s.plan.pitch,
		"factor": s.plan.factor,
		"spread": s.plan.spread_at_30,
		"anim": s.anim,
		"count": s.army.real_count(),
		"volleys": s.volleys,
		"shadow": s.troops.shadow,
		"warnings": s.acts.warnings_on,
		"overlay": s.overlay.visible,
	}
	for key: String in ["bullets_on", "animated", "between_frames", "normal_map", "half_textures"]:
		_kept[key] = s.get(key)
	s.overlay.visible = false


func _restore_choices() -> void:
	var s := _stage
	for key: String in ["bullets_on", "animated", "between_frames", "normal_map", "half_textures"]:
		s.set(key, _kept[key])
	s.sway = false
	s.view = _kept["view"]
	s.troops.shadow = _kept["shadow"]
	s.acts.warnings_on = _kept["warnings"]
	s.overlay.visible = _kept["overlay"]
	s.set_model(_kept["model"])
	s.set_env(_kept["env"])
	s.plan.pitch = _kept["pitch"]
	s.plan.factor = _kept["factor"]
	s.set_spread(_kept["spread"])
	s.set_mode(_kept["mode"])
	s.set_anim(_kept["anim"])
	s.set_volleys(_kept["volleys"])
	s.restart(_kept["count"])
