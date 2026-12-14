class_name PerfMonitor
extends RefCounted
## Frame and sim timings for the perf panel (TEST_PLAN.md 5.2). Live values cover the last
## second. A measurement starts after WARMUP_SECONDS (the stress scene spawns everything on its
## first frames) and lasts MEASURE_SECONDS; then the result freezes so it can be read off.
## Minimum FPS is the lowest one-second window inside the measurement.

enum Stage { WARMUP, MEASURING, DONE }

const WINDOW_SECONDS := 1.0
const WARMUP_SECONDS := 3.0
const MEASURE_SECONDS := 60.0

# Last full one-second window.
var fps: float = 0.0
var sim_ms: float = 0.0
var sim_max_ms: float = 0.0
var render_ms: float = 0.0
var steps_per_frame: float = 0.0
# Measurement.
var stage: Stage = Stage.WARMUP
var stage_elapsed: float = 0.0
var result_avg_fps: float = 0.0
var result_min_fps: float = 0.0
var result_sim_median_ms: float = 0.0
var result_sim_p95_ms: float = 0.0
var result_render_ms: float = 0.0

var _win_time: float = 0.0
var _win_frames: int = 0
var _win_steps: int = 0
var _win_sim_usec: int = 0
var _win_sim_max_usec: int = 0
var _win_render_usec: int = 0
var _m_frames: int = 0
var _m_min_fps: float = INF
var _m_render_usec: int = 0
var _m_steps := PackedFloat64Array()


func reset() -> void:
	stage = Stage.WARMUP
	stage_elapsed = 0.0
	_win_time = 0.0
	_win_frames = 0
	_win_steps = 0
	_win_sim_usec = 0
	_win_sim_max_usec = 0
	_win_render_usec = 0
	_m_frames = 0
	_m_min_fps = INF
	_m_render_usec = 0
	_m_steps.clear()


func add_step(usec: int) -> void:
	_win_steps += 1
	_win_sim_usec += usec
	_win_sim_max_usec = maxi(_win_sim_max_usec, usec)
	if stage == Stage.MEASURING:
		_m_steps.append(usec / 1000.0)


func end_frame(delta: float, render_usec: int) -> void:
	_win_time += delta
	_win_frames += 1
	_win_render_usec += render_usec
	stage_elapsed += delta
	if stage == Stage.MEASURING:
		_m_frames += 1
		_m_render_usec += render_usec
	if _win_time >= WINDOW_SECONDS:
		_close_window()
	if stage == Stage.WARMUP and stage_elapsed >= WARMUP_SECONDS:
		_enter(Stage.MEASURING)
	elif stage == Stage.MEASURING and stage_elapsed >= MEASURE_SECONDS:
		_finish()


func _close_window() -> void:
	fps = _win_frames / _win_time
	sim_ms = (_win_sim_usec / 1000.0) / maxi(_win_steps, 1)
	sim_max_ms = _win_sim_max_usec / 1000.0
	render_ms = (_win_render_usec / 1000.0) / maxi(_win_frames, 1)
	steps_per_frame = float(_win_steps) / _win_frames
	if stage == Stage.MEASURING:
		_m_min_fps = minf(_m_min_fps, fps)
	_win_time = 0.0
	_win_frames = 0
	_win_steps = 0
	_win_sim_usec = 0
	_win_sim_max_usec = 0
	_win_render_usec = 0


func _enter(next: Stage) -> void:
	stage = next
	stage_elapsed = 0.0
	# Windows straddling the stage change would mix warm-up frames into the measurement.
	_win_time = 0.0
	_win_frames = 0
	_win_steps = 0
	_win_sim_usec = 0
	_win_sim_max_usec = 0
	_win_render_usec = 0


func _finish() -> void:
	result_avg_fps = _m_frames / maxf(stage_elapsed, 0.001)
	result_min_fps = _m_min_fps if _m_min_fps < INF else result_avg_fps
	var stats := TimingStats.summarize(_m_steps)
	result_sim_median_ms = stats["median"]
	result_sim_p95_ms = stats["p95"]
	result_render_ms = (_m_render_usec / 1000.0) / maxi(_m_frames, 1)
	stage = Stage.DONE
