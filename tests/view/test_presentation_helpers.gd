extends GutTest
## Pure helpers of the presentation layer: text formatting, placeholder sounds, perf monitor.


func test_status_line_shows_soldiers_and_kills() -> void:
	assert_eq(BattleHud.status_text(3, 0, 12), "士兵 3   擊殺 12")


func test_count_shows_the_reserve_only_when_there_is_one() -> void:
	assert_eq(BattleHud.count_text(300, 120), "300 (+120)")
	assert_eq(BattleHud.count_text(300, 0), "300")
	assert_eq(BattleHud.status_text(300, 120, 5), "士兵 300 (+120)   擊殺 5")


func test_power_is_a_rounded_number() -> void:
	assert_eq(BattleHud.power_text(1234.56), "戰力 1235")
	assert_eq(BattleHud.power_text(0.0), "戰力 0")


func test_bonus_text_lists_only_nonzero_bonuses() -> void:
	assert_eq(BattleHud.bonus_text(0.0, 0.0, 0.0), "")
	assert_eq(BattleHud.bonus_text(0.2, 0.0, 0.0), "ATK +20%")
	assert_eq(BattleHud.bonus_text(0.2, 0.15, 0.2), "ATK +20%  SPD +15%  RANGE +20%")
	assert_eq(BattleHud.bonus_text(0.125, 0.0, 0.0), "ATK +12.5%")


func test_number_text_has_at_most_one_decimal() -> void:
	assert_eq(TextFormat.trim(1.5), "1.5")
	assert_eq(TextFormat.trim(2.0), "2")
	assert_eq(TextFormat.trim(1.25), "1.3")
	assert_eq(TextFormat.signed_count(12.0), "+12")
	assert_eq(TextFormat.signed_count(-8.0), "−8")
	assert_eq(TextFormat.signed_count(0.0), "+0")


func test_placeholder_sounds_are_short_and_not_silent() -> void:
	for wav in [
		SfxBank.gunshot(),
		SfxBank.kill(),
		SfxBank.gate_good(),
		SfxBank.gate_bad(),
		SfxBank.gate_tick(),
		SfxBank.landing(),
		SfxBank.crate_break(),
		SfxBank.seal_break(),
		SfxBank.dull(),
		SfxBank.warning(),
		SfxBank.boom(),
		SfxBank.victory(),
	]:
		assert_between(wav.get_length(), 0.05, 0.3)
		var loudest := 0
		for i in range(0, wav.data.size(), 2):
			loudest = maxi(loudest, absi(wav.data.decode_s16(i)))
		assert_gt(loudest, 8000)


func test_a_burst_of_one_rare_event_plays_its_sound_once() -> void:
	var sfx := SfxPlayer.new()
	add_child_autofree(sfx)
	var players := sfx.find_children("*", "AudioStreamPlayer", false, false)
	var before := _playing(players)
	for k in 5:
		sfx.play(SfxPlayer.OneShot.CRATE)
	assert_eq(_playing(players) - before, 1)


func _playing(players: Array[Node]) -> int:
	var n := 0
	for p in players:
		if (p as AudioStreamPlayer).playing:
			n += 1
	return n


func test_perf_monitor_measures_after_warmup_and_freezes_result() -> void:
	var m := PerfMonitor.new()
	m.reset()
	var frames := int((PerfMonitor.WARMUP_SECONDS + PerfMonitor.MEASURE_SECONDS) * 60.0) + 120
	for k in frames:
		m.add_step(2000)
		# One slow second inside the measurement: 30 FPS.
		var slow := k > 600 and k <= 630
		m.end_frame(1.0 / 30.0 if slow else 1.0 / 60.0, 500, 200)
	assert_eq(m.stage, PerfMonitor.Stage.DONE)
	assert_almost_eq(m.result_min_fps, 30.0, 1.0)
	assert_between(m.result_avg_fps, 58.0, 60.0)
	assert_almost_eq(m.result_sim_median_ms, 2.0, 0.001)
	assert_almost_eq(m.result_render_ms, 0.5, 0.001)
	assert_almost_eq(m.result_army_ms, 0.2, 0.001)
	assert_almost_eq(m.result_frames["median"], 16.67, 0.01)
	assert_almost_eq(m.result_frames["max"], 33.33, 0.01)
	assert_string_contains(PerfPanel.measurement_text(m), "P99")


func test_the_endurance_run_shows_a_phone_that_slows_down() -> void:
	var m := PerfMonitor.new()
	m.reset(PerfMonitor.ENDURANCE_SECONDS)
	while m.stage != PerfMonitor.Stage.DONE:
		var late := m.stage == PerfMonitor.Stage.MEASURING and m.stage_elapsed > 200.0
		m.end_frame(1.0 / 40.0 if late else 1.0 / 60.0, 500)
	assert_almost_eq(m.result_first_fps, 60.0, 0.5)
	assert_almost_eq(m.result_last_fps, 40.0, 0.5)
	assert_string_contains(PerfPanel.measurement_text(m), "前／後 30 秒")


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
	assert_eq(buttons.size(), 2)
	for b in buttons:
		(b as Button).pressed.emit()
	assert_null(panel.get("_monitor"))


func test_the_gate_tick_is_spaced_even_when_a_gate_grows_every_frame() -> void:
	var sfx := SfxPlayer.new()
	add_child_autofree(sfx)
	var plays := 0
	for frame in 30:
		sfx.gate_grew()
		sfx.flush(1.0 / 60.0)
		for player in sfx._tick_players:
			if player.playing:
				plays += 1
				player.stop()
	# Half a second of growth at 0.07 s apart: 7 or 8 ticks, not 30.
	assert_between(plays, 6, 9)
