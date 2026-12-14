extends GutTest
## Pure helpers of the presentation layer: text formatting, placeholder sounds, perf monitor.


func test_status_line_shows_soldiers_and_kills() -> void:
	assert_eq(BattleHud.status_text(3, 12), "士兵 3   擊殺 12")


func test_defeat_text_shows_kills_time_and_seed() -> void:
	assert_eq(FailPanel.result_text(7, 42.9, 123), "擊殺 7\n存活 42 秒\nseed 123")


func test_placeholder_sounds_are_short_and_not_silent() -> void:
	for wav in [SfxBank.gunshot(), SfxBank.kill()]:
		assert_between(wav.get_length(), 0.05, 0.3)
		var loudest := 0
		for i in range(0, wav.data.size(), 2):
			loudest = maxi(loudest, absi(wav.data.decode_s16(i)))
		assert_gt(loudest, 8000)


func test_perf_monitor_measures_after_warmup_and_freezes_result() -> void:
	var m := PerfMonitor.new()
	m.reset()
	var frames := int((PerfMonitor.WARMUP_SECONDS + PerfMonitor.MEASURE_SECONDS) * 60.0) + 120
	for k in frames:
		m.add_step(2000)
		# One slow second inside the measurement: 30 FPS.
		var slow := k > 600 and k <= 630
		m.end_frame(1.0 / 30.0 if slow else 1.0 / 60.0, 500)
	assert_eq(m.stage, PerfMonitor.Stage.DONE)
	assert_almost_eq(m.result_min_fps, 30.0, 1.0)
	assert_between(m.result_avg_fps, 58.0, 60.0)
	assert_almost_eq(m.result_sim_median_ms, 2.0, 0.001)
	assert_almost_eq(m.result_render_ms, 0.5, 0.001)


func test_timing_stats_percentiles() -> void:
	var samples := PackedFloat64Array()
	for i in range(1, 101):
		samples.append(float(i))
	var stats := TimingStats.summarize(samples)
	assert_eq(stats["median"], 50.0)
	assert_eq(stats["p95"], 95.0)
	assert_eq(stats["max"], 100.0)


func test_perf_panel_button_is_harmless_before_bind() -> void:
	var panel := PerfPanel.new()
	add_child_autofree(panel)
	var buttons := panel.find_children("*", "Button", true, false)
	assert_eq(buttons.size(), 1)
	(buttons[0] as Button).pressed.emit()
	assert_null(panel.get("_monitor"))
