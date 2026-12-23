extends GutTest
## The performance tests of the R5 prototype: the arithmetic of the frame times, what each case
## sets up, and that a run ends with a report and with the player's own choices.

const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")
const Table := preload("res://prototypes/infantry/r5/r5_perf_table.gd")

var _bank: Bank
var _preview: Preview


func before_all() -> void:
	Models.folder = "res://no_such_folder/"
	var scene := Fixture.scene()
	_bank = Bank.new()
	_bank.build(scene)
	scene.free()


func after_all() -> void:
	Models.folder = Models.FOLDER


func before_each() -> void:
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	add_child_autofree(_preview)
	var perf := _preview.perf()
	perf.measure_seconds = 0.05
	perf.soak_seconds = 0.05
	perf.warm_seconds = 0.01


func _adopt() -> void:
	for model: Models.Model in [Models.Model.LITE, Models.Model.STANDARD]:
		_preview.stage().models.adopt(model, _bank)
	_preview.stage().set_model(Models.Model.STANDARD)


func test_summary_of_even_frames() -> void:
	var stats := Stats.new(1000)
	for i in 300:
		stats.add(10.0)
	var out := stats.summary()
	assert_almost_eq(out["mean"], 100.0, 0.001)
	assert_almost_eq(out["lowest"], 100.0, 0.001)
	assert_eq([out["p50"], out["p95"], out["p99"], out["frames"]], [10.0, 10.0, 10.0, 300])


func test_percentiles_use_the_nearest_rank() -> void:
	var stats := Stats.new(200)
	for i in range(100, 0, -1):
		stats.add(float(i))
	var out := stats.summary()
	assert_eq([out["p50"], out["p95"], out["p99"], out["longest"]], [50.0, 95.0, 99.0, 100.0])
	assert_almost_eq(out["mean"], 100.0 * 1000.0 / 5050.0, 0.001)


func test_mean_fps_counts_time_not_frames() -> void:
	var stats := Stats.new(100)
	stats.add(10.0)
	stats.add(30.0)
	assert_almost_eq(stats.summary()["mean"], 50.0, 0.001)


func test_lowest_fps_is_the_worst_second() -> void:
	var stats := Stats.new(1000)
	for i in 200:
		stats.add(10.0)
	for i in 50:
		stats.add(20.0)
	for i in 200:
		stats.add(10.0)
	assert_almost_eq(stats.summary()["lowest"], 50.0, 0.5)
	stats.clear()
	for i in 300:
		stats.add(10.0 if i != 150 else 60.0)
	assert_gt(stats.summary()["lowest"], 90.0, "one long frame is not a slow second")


func test_old_samples_make_room() -> void:
	var stats := Stats.new(10)
	for i in 25:
		stats.add(float(i))
	var out := stats.summary()
	assert_eq(stats.size(), 10)
	assert_eq(out["longest"], 24.0)
	assert_eq(out["p50"], 19.0)
	assert_eq(Stats.new(5).summary()["frames"], 0, "and nothing at all is fine")


func test_targets() -> void:
	var good := {"mean": 60.0, "lowest": 50.0, "p95": 20.0}
	assert_true(Stats.passes(good))
	for key: String in good:
		var bad := good.duplicate()
		bad[key] += 1.0 if key == "p95" else -1.0
		assert_false(Stats.passes(bad), key)


func test_a_screen_that_holds_60_hz_passes() -> void:
	for hz: float in [59.94, 60.0]:
		var stats := Stats.new(2000)
		for i in 1200:
			stats.add(1000.0 / hz + (0.3 if i % 2 == 0 else -0.3))
		assert_true(Stats.passes(stats.summary()), "%s Hz" % hz)
	assert_false(Stats.passes({"mean": 59.4, "lowest": 58.0, "p95": 17.0}))
	assert_false(Stats.passes({"mean": 61.0, "lowest": 58.0, "p95": 20.1}))


func test_the_eight_cases_set_the_stage() -> void:
	_adopt()
	var stage := _preview.stage()
	var cases := Cases.of(Cases.Kind.CASES)
	assert_eq(cases.size(), 8)
	var drawn := [300, 300, 300, 150, 150, 150, 150, 300]
	for i in cases.size():
		Cases.apply(cases[i], stage)
		stage.step(1.0 / 60.0)
		assert_eq(stage.army.real_count(), 300)
		assert_eq(stage.army.frame.figure_count, drawn[i], cases[i]["name"])
		assert_eq(stage.model, cases[i]["model"])
	assert_eq(stage.env, Stage.Env.ISLAND, "the last one is the heaviest")
	assert_true(stage.acts.busy)


func test_the_busy_scene_loses_nobody() -> void:
	_adopt()
	var stage := _preview.stage()
	Cases.apply(Cases.of(Cases.Kind.SOAK)[0], stage)
	for i in 60 * 15:
		stage.step(1.0 / 60.0)
	assert_eq(stage.army.real_count(), 300)
	assert_true(stage.acts.busy)


func test_a_run_reports_every_case_and_gives_the_choices_back() -> void:
	_adopt()
	var stage := _preview.stage()
	stage.set_model(Models.Model.LITE)
	stage.set_mode(Rules.Mode.C2)
	stage.set_env(Stage.Env.LANE)
	stage.set_count(50)
	stage.plan.pitch = 36.0
	var perf := _preview.perf()
	perf.start(Cases.Kind.COMPARE, stage)
	assert_true(perf.is_running())
	assert_string_contains(perf.status(), "1 / 5")
	await wait_for_signal(perf.finished, 20.0)
	assert_false(perf.is_running())
	var rows: Array = perf.last_report["rows"]
	assert_eq(rows.size(), 5)
	assert_eq([rows[0]["drawn"], rows[2]["drawn"]], [300, 0])
	for row: Dictionary in rows:
		assert_gt(row["frames"], 0, row["name"])
	assert_eq([stage.model, stage.army.mode()], [Models.Model.LITE, Rules.Mode.C2])
	assert_eq([stage.env, stage.army.real_count()], [Stage.Env.LANE, 50])
	assert_eq(stage.plan.pitch, 36.0)
	assert_false(stage.sway)
	assert_true(FileAccess.file_exists(perf.saved_to))
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(perf.saved_to))
	assert_eq((saved["rows"] as Array).size(), 5)
	DirAccess.remove_absolute(perf.saved_to)


func test_missing_models_are_rows_without_numbers() -> void:
	var perf := _preview.perf()
	perf.start(Cases.Kind.CASES, _preview.stage())
	await wait_for_signal(perf.finished, 20.0)
	var rows: Array = perf.last_report["rows"]
	assert_eq(rows.size(), 8)
	assert_false(rows[0]["missing"], "R2 is always there")
	for i in range(1, 8):
		assert_true(rows[i]["missing"])
	_preview.show_report(perf.last_report)
	assert_true(_preview.table().visible)
	DirAccess.remove_absolute(perf.saved_to)
	perf.start(Cases.Kind.SOAK, _preview.stage())
	assert_false(perf.is_running(), "nothing to measure ends at once")
	DirAccess.remove_absolute(perf.saved_to)


func test_stopping_before_the_first_row_reports_nothing() -> void:
	_adopt()
	var perf := _preview.perf()
	perf.warm_seconds = 5.0
	perf.start(Cases.Kind.CASES, _preview.stage())
	await wait_process_frames(3)
	assert_true(_preview.go_back(), "the back button stops a test")
	assert_false(perf.is_running())
	assert_true(perf.last_report.is_empty())
	assert_false(_preview.table().visible)


func test_stopping_keeps_the_finished_rows() -> void:
	_adopt()
	var perf := _preview.perf()
	perf.start(Cases.Kind.SOAK, _preview.stage())
	while perf._rows.size() < 2:
		await wait_process_frames(1)
	assert_true(_preview.go_back())
	assert_false(perf.is_running())
	assert_eq((perf.last_report["rows"] as Array).size(), 2)
	assert_true(perf.last_report["stopped"])
	assert_true(_preview.table().visible)
	assert_string_contains("".join(Table.warnings(perf.last_report)), "2 / 10")
	DirAccess.remove_absolute(perf.saved_to)


## The time away must count for nothing: no sample, no part of the row, and a phone that cooled
## down warms up again, also in the middle of the endurance test.
func test_coming_back_starts_the_row_over() -> void:
	_adopt()
	var perf := _preview.perf()
	perf.start(Cases.Kind.SOAK, _preview.stage())
	perf.soak_seconds = 0.4
	while perf._rows.size() < 1 or perf._stats.size() < 3:
		await wait_process_frames(1)
	assert_eq(perf._warm, 0.0, "later rows go on without a warm-up")
	perf.warm_seconds = 0.2
	_preview.notification(NOTIFICATION_APPLICATION_PAUSED)
	var samples := perf._stats.size()
	OS.delay_msec(500)
	await wait_process_frames(2)
	assert_eq([perf._rows.size(), perf._stats.size()], [1, samples], "nothing is timed meanwhile")
	_preview.notification(NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(perf._stats.size(), 0)
	assert_almost_eq(perf._left, 0.4, 0.001)
	assert_gt(perf._warm, 0.0)
	while perf._rows.size() < 3:
		await wait_process_frames(1)
	var cut: Array = perf._rows.map(func(row: Dictionary) -> bool: return row["interrupted"])
	assert_eq(cut, [false, true, false])
	assert_lt(perf._rows[1]["longest"], 400.0)
	perf.stop()
	assert_string_contains("".join(Table.warnings(perf.last_report)), "不是連續五分鐘")
	DirAccess.remove_absolute(perf.saved_to)


func test_the_table_tells_memory_and_a_slow_screen() -> void:
	var rows: Array = []
	for free: int in [4 << 30, 2 << 30, 3 << 30]:
		rows.append({"missing": false, "memory_available": free, "texture_bytes": 5 << 20})
	var line := Table.memory(rows)
	for part: String in ["第一列 4.0", "最後一列 3.0", "最低 2.0"]:
		assert_string_contains(line, part)
	var report := {"stopped": false, "rows": [], "kind": Cases.Kind.CASES, "refresh_hz": 60.0}
	assert_eq(Table.warnings(report).size(), 1)
	report["refresh_hz"] = 120.0
	assert_eq(Table.warnings(report).size(), 0)


func test_the_table_states_the_smoothing_it_was_measured_with() -> void:
	_adopt()
	var perf := _preview.perf()
	for level: Array in [[Viewport.MSAA_DISABLED, "MSAA 關（同正式遊戲）"], [Viewport.MSAA_2X, "MSAA 2×"]]:
		get_viewport().msaa_3d = level[0]
		perf.start(Cases.Kind.CASES, _preview.stage())
		await wait_for_signal(perf.finished, 20.0)
		var shown := ""
		for label: Label in _preview.table().find_children("*", "Label", true, false):
			shown += label.text
		assert_string_contains(shown, level[1])
		assert_eq(shown.contains("不能算數"), level[0] != Viewport.MSAA_DISABLED)
		DirAccess.remove_absolute(perf.saved_to)
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
