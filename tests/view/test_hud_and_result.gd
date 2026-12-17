extends GutTest
## The P3 HUD (progress, boss bar, crate boosts, combo) and the result screen for both outcomes
## (P3-4, P3-6, GAME_DESIGN.md 11). Layout and colour are for the phone acceptance list.


func _boss_world() -> SimWorld:
	var w := SimTestKit.world()
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _hud(w: SimWorld) -> BattleHud:
	var hud := BattleHud.new()
	add_child_autofree(hud)
	hud.bind(w, PerfMonitor.new())
	return hud


func _visible_texts(root: Node) -> PackedStringArray:
	var out: PackedStringArray = []
	for node in root.find_children("*", "Label", true, false):
		var label := node as Label
		if label.is_visible_in_tree():
			out.append(label.text)
	return out


func test_buff_text_shows_active_boosts_with_seconds_left() -> void:
	assert_eq(BattleHud.buff_text(0.0, 0.0, 0.0, 0.0), "")
	assert_eq(BattleHud.buff_text(0.5, 3.2, 0.0, 0.0), "射速 +50% 4s")
	assert_eq(BattleHud.buff_text(0.5, 1.0, 0.25, 5.0), "射速 +50% 1s  攻擊 +25% 5s")
	assert_eq(BattleHud.buff_text(0.5, 0.0, 0.0, 0.0), "", "a spent boost is gone")


func test_combo_shows_from_the_second_kill_and_hides_when_it_lapses() -> void:
	assert_eq(BattleHud.combo_text(0), "")
	assert_eq(BattleHud.combo_text(1), "")
	assert_eq(BattleHud.combo_text(2), "Combo 2")
	assert_eq(BattleHud.combo_text(37), "Combo 37")


func test_progress_bar_follows_the_level_and_gives_way_to_the_boss_bar() -> void:
	var w := SimTestKit.world()
	SimTestKit.run(w, 60)
	var hud := _hud(w)
	var progress := hud.find_children("*", "ProgressBar", true, false)[0] as ProgressBar
	var bar := hud.find_children("*", "BossBar", true, false)[0] as BossBar
	assert_true(progress.visible)
	assert_false(bar.visible)
	assert_almost_eq(progress.value, w.level.progress, 1e-6)
	assert_gt(progress.value, 0.0)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	hud.refresh()
	assert_false(progress.visible)
	assert_true(bar.visible)
	assert_eq(bar.boss_name(), w.boss.display_name)
	assert_eq(bar.marks, w.boss.phase_thresholds, "a tick at every phase threshold")
	assert_almost_eq(bar.fill, 1.0, 1e-6)


func test_boss_bar_empties_with_the_boss() -> void:
	var w := _boss_world()
	var hud := _hud(w)
	SimTestKit.state(w).boss_hp = w.boss.max_hp * 0.25
	hud.refresh()
	var bar := hud.find_children("*", "BossBar", true, false)[0] as BossBar
	assert_almost_eq(bar.fill, 0.25, 1e-6)


## P4-A2: the time pressure only pulses the bar (no words); the full enrage says 極限狂暴. The test
## boss's enrage starts at 10 s and is full at 20 s.
func test_boss_bar_warns_of_the_time_pressure_without_words() -> void:
	var w := _boss_world()
	var hud := _hud(w)
	hud.refresh()
	var bar := hud.find_children("*", "BossBar", true, false)[0] as BossBar
	assert_eq(bar.boss_name(), w.boss.display_name)
	assert_eq(bar.pressure, 0.0)
	SimTestKit.state(w).boss_time = 15.0
	hud.refresh()
	assert_eq(bar.boss_name(), w.boss.display_name, "no text for the time pressure")
	assert_gt(bar.pressure, 0.0, "but the bar warns")
	SimTestKit.state(w).boss_time = 25.0
	hud.refresh()
	assert_eq(bar.boss_name(), w.boss.display_name + "  極限狂暴")


func test_boss_bar_names_and_colours_the_health_phase() -> void:
	var w := _boss_world()
	var hud := _hud(w)
	hud.refresh()
	var bar := hud.find_children("*", "BossBar", true, false)[0] as BossBar
	var calm := bar.fill_color()
	BossSim.damage(SimTestKit.state(w), w.boss.hp * 0.6, 0.0, 0.0)
	hud.refresh()
	assert_eq(bar.boss_name(), w.boss.display_name + "  激怒")
	assert_ne(bar.fill_color(), calm)


func test_hud_shows_combo_and_boosts_from_the_world() -> void:
	var w := SimTestKit.world()
	var hud := _hud(w)
	assert_false(_visible_texts(hud).has("Combo 3"))
	var s := SimTestKit.state(w)
	s.combo = 3
	s.buff_spd = 0.5
	s.buff_spd_left = 2.5
	hud.refresh()
	var texts := _visible_texts(hud)
	assert_has(texts, "Combo 3")
	assert_has(texts, "射速 +50% 3s")
	s.combo = 0
	hud.refresh()
	assert_false(_visible_texts(hud).has("Combo 3"), "hidden once the combo lapsed")


func test_result_text_lists_kills_peak_combo_time_and_seed() -> void:
	assert_eq(
		ResultPanel.result_text(false, 7, 64, 12, 42.9, 123),
		"擊殺 7\n最高人數 64\n最高 Combo 12\n存活 42 秒\nseed 123"
	)
	assert_eq(ResultPanel.result_text(true, 1, 2, 3, 99.5, 5).split("\n")[3], "通關 99 秒")


func test_result_panel_after_a_defeat() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 4242)
	w.step(SimTestKit.input(0.0, 3))
	var lost := func(x: SimWorld) -> bool: return x.phase == SimWorld.Phase.LOST
	assert_gte(SimTestKit.run_until(w, lost), 0)
	var panel := ResultPanel.new()
	add_child_autofree(panel)
	panel.show_result(w)
	assert_true(panel.visible)
	assert_eq(panel.title(), "全軍覆沒")
	assert_string_contains(panel.stats(), "擊殺 %d" % w.kills)
	assert_string_contains(panel.stats(), "最高人數 %d" % w.peak_soldiers)
	assert_string_contains(panel.stats(), "seed 4242")


func test_result_panel_after_a_win() -> void:
	var w := _boss_world()
	SimTestKit.state(w).boss_hp = 0.5
	var won := func(x: SimWorld) -> bool: return x.phase == SimWorld.Phase.WON
	assert_gte(SimTestKit.run_until(w, won), 0, "the next bullet on the boss wins")
	var panel := ResultPanel.new()
	add_child_autofree(panel)
	panel.show_result(w, false)
	assert_eq(panel.title(), "勝利")
	assert_string_contains(panel.stats(), "seed %d" % w.run_seed)
	assert_string_contains(panel.stats(), "最高人數 %d" % w.peak_soldiers)
	var menu_buttons := panel.find_children("*", "Button", true, false).filter(
		func(b: Node) -> bool: return (b as Button).text == "主選單"
	)
	assert_false((menu_buttons[0] as Button).visible, "no menu to go back to")
