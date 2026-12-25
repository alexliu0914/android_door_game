class_name PerfMonitor
extends RefCounted
## Frame and sim timings for the perf panel (TEST_PLAN.md 5.2). Live values cover the last
## second. A measurement starts after WARMUP_SECONDS (the stress scene spawns everything on its
## first frames) and lasts measure_seconds; then the result freezes so it can be read off.
## Minimum FPS is the lowest one-second window inside the measurement. The five-minute run
## (P4-A6.1) also gives the first and the last half minute, which shows a phone that slows down as
## it warms up, and how much memory grew.

enum Stage { WARMUP, MEASURING, DONE }

const WINDOW_SECONDS := 1.0
const WARMUP_SECONDS := 3.0
const MEASURE_SECONDS := 60.0
const ENDURANCE_SECONDS := 300.0
const PART_SECONDS := 30.0

# Last full one-second window.
var fps: float = 0.0
var sim_ms: float = 0.0
var sim_max_ms: float = 0.0
var render_ms: float = 0.0
## Of render_ms, the soldiers: following the real army and filling their instance buffers.
var army_ms: float = 0.0
var steps_per_frame: float = 0.0
# Measurement.
var stage: Stage = Stage.WARMUP
var stage_elapsed: float = 0.0
var measure_seconds: float = MEASURE_SECONDS
var result_avg_fps: float = 0.0
var result_min_fps: float = 0.0
var result_sim_median_ms: float = 0.0
var result_sim_p95_ms: float = 0.0
var result_render_ms: float = 0.0
var result_army_ms: float = 0.0
## Frame times: TimingStats.summarize() of every frame of the measurement, in milliseconds.
var result_frames := {}
## Average FPS of the first and the last PART_SECONDS, and megabytes gained in between.
var result_first_fps: float = 0.0
var result_last_fps: float = 0.0
var result_memory_mb: float = 0.0

var _win_time: float = 0.0
var _win_frames: int = 0
var _win_steps: int = 0
var _win_sim_usec: int = 0
var _win_sim_max_usec: int = 0
var _win_render_usec: int = 0
var _win_army_usec: int = 0
var _m_frames: int = 0
var _m_min_fps: float = INF
var _m_render_usec: int = 0
var _m_army_usec: int = 0
var _m_memory: float = 0.0
var _m_steps := PackedFloat64Array()
var _m_times := PackedFloat64Array()


## Starts over with a warm-up, then measures for `seconds`.
func reset(seconds: float = MEASURE_SECONDS) -> void:
	measure_seconds = seconds
	stage = Stage.WARMUP
	stage_elapsed = 0.0
	_clear_window()
	_m_frames = 0
	_m_min_fps = INF
	_m_render_usec = 0
	_m_army_usec = 0
	_m_steps.clear()
	_m_times.clear()


func add_step(usec: int) -> void:
	_win_steps += 1
	_win_sim_usec += usec
	_win_sim_max_usec = maxi(_win_sim_max_usec, usec)
	if stage == Stage.MEASURING:
		_m_steps.append(usec / 1000.0)


func end_frame(delta: float, render_usec: int, army_usec: int = 0) -> void:
	_win_time += delta
	_win_frames += 1
	_win_render_usec += render_usec
	_win_army_usec += army_usec
	stage_elapsed += delta
	if stage == Stage.MEASURING:
		_m_frames += 1
		_m_render_usec += render_usec
		_m_army_usec += army_usec
		_m_times.append(delta * 1000.0)
	if _win_time >= WINDOW_SECONDS:
		_close_window()
	if stage == Stage.WARMUP and stage_elapsed >= WARMUP_SECONDS:
		_enter(Stage.MEASURING)
	elif stage == Stage.MEASURING and stage_elapsed >= measure_seconds:
		_finish()


func _close_window() -> void:
	fps = _win_frames / _win_time
	sim_ms = (_win_sim_usec / 1000.0) / maxi(_win_steps, 1)
	sim_max_ms = _win_sim_max_usec / 1000.0
	render_ms = (_win_render_usec / 1000.0) / maxi(_win_frames, 1)
	army_ms = (_win_army_usec / 1000.0) / maxi(_win_frames, 1)
	steps_per_frame = float(_win_steps) / _win_frames
	if stage == Stage.MEASURING:
		_m_min_fps = minf(_m_min_fps, fps)
	_clear_window()


func _enter(next: Stage) -> void:
	stage = next
	stage_elapsed = 0.0
	_m_memory = memory_mb()
	# Windows straddling the stage change would mix warm-up frames into the measurement.
	_clear_window()


func _clear_window() -> void:
	_win_time = 0.0
	_win_frames = 0
	_win_steps = 0
	_win_sim_usec = 0
	_win_sim_max_usec = 0
	_win_render_usec = 0
	_win_army_usec = 0


## Megabytes of video memory plus, where the build reports it (debug), the engine's own.
static func memory_mb() -> float:
	var bytes := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	return (bytes + Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0


func _finish() -> void:
	result_avg_fps = _m_frames / maxf(stage_elapsed, 0.001)
	result_min_fps = _m_min_fps if _m_min_fps < INF else result_avg_fps
	var stats := TimingStats.summarize(_m_steps)
	result_sim_median_ms = stats["median"]
	result_sim_p95_ms = stats["p95"]
	result_render_ms = (_m_render_usec / 1000.0) / maxi(_m_frames, 1)
	result_army_ms = (_m_army_usec / 1000.0) / maxi(_m_frames, 1)
	result_frames = TimingStats.summarize(_m_times)
	result_first_fps = _fps_of_part(false)
	result_last_fps = _fps_of_part(true)
	result_memory_mb = memory_mb() - _m_memory
	stage = Stage.DONE


func _fps_of_part(from_end: bool) -> float:
	var time := 0.0
	var n := 0
	while n < _m_times.size() and time < PART_SECONDS * 1000.0:
		time += _m_times[_m_times.size() - 1 - n if from_end else n]
		n += 1
	return n * 1000.0 / maxf(time, 0.001)
