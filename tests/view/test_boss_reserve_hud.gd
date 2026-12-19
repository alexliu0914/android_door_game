extends GutTest
## What the player is told about the reserve in the boss fight (P4-A5, ARCHITECTURE.md 4.18):
## the HUD line, the reinforcement's banner and buzz, and the reason on the result screen. Layout
## and legibility are for the phone acceptance list.


func after_each() -> void:
	Haptics.enabled = true


func _hud(w: SimWorld) -> BattleHud:
	var hud := BattleHud.new()
	add_child_autofree(hud)
	hud.bind(w, PerfMonitor.new())
	return hud


func test_reserve_text_names_the_wait_the_refill_and_the_reinforcement() -> void:
	assert_eq(BattleHud.reserve_text(200, 0.0, false, 15.0, false, false), "預備隊待命\n緊急增援：可用")
	assert_eq(BattleHud.reserve_text(200, 1.26, false, 15.0, false, false), "補兵等待 1.3 秒\n緊急增援：可用")
	assert_eq(BattleHud.reserve_text(200, 0.0, true, 15.0, false, false), "補兵中 +15／秒\n緊急增援：可用")
	assert_eq(
		BattleHud.reserve_text(200, 0.0, true, 15.0, true, false), "補兵中 +15／秒\n緊急增援已用盡：再次全滅即戰敗"
	)
	assert_eq(BattleHud.reserve_text(0, 0.5, false, 15.0, false, false), "預備隊 0\n無預備隊：全滅即戰敗")


func test_reserve_text_says_the_ordinary_refill_stopped_and_nothing_about_waiting() -> void:
	var stopped := "正常補兵已停止\n"
	assert_eq(BattleHud.reserve_text(200, 0.0, false, 15.0, false, true), stopped + "緊急增援：可用")
	assert_eq(
		BattleHud.reserve_text(200, 1.3, true, 15.0, true, true),
		stopped + "緊急增援已用盡：再次全滅即戰敗",
		"never a wait or a rate once stopped"
	)
	assert_eq(BattleHud.reserve_text(0, 0.0, false, 15.0, false, true), "預備隊 0\n無預備隊：全滅即戰敗")


func test_reserve_line_follows_the_stop_and_then_the_spent_reinforcement() -> void:
	var w := BossRefillKit.fight(300, 200, {"bosses.bosses.0.enrage.strip_width": 9.0})
	var hud := _hud(w)
	var input := SimInput.new()
	input.boss_attack = BossAttack.Force.CHARGE
	input.boss_hold = true
	input.boss_time_to = w.boss.enrage_full_at
	w.step(input)
	input.clear_commands()
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.boss.refill_stopped)
	hud.refresh()
	assert_true(w.boss.refill_stopped)
	assert_eq(hud.reserve_line().text, "正常補兵已停止\n緊急增援：可用")
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL)
	hud.refresh()
	assert_eq(hud.reserve_line().text, "正常補兵已停止\n緊急增援：可用", "it stays that way")
	BossRefillKit.wipe(w)
	hud.refresh()
	assert_eq(hud.reserve_line().text, "正常補兵已停止\n緊急增援已用盡：再次全滅即戰敗")


func test_last_stand_is_a_spent_reinforcement_or_an_empty_reserve() -> void:
	assert_false(BattleHud.last_stand(1, false))
	assert_true(BattleHud.last_stand(1, true))
	assert_true(BattleHud.last_stand(0, false))


func test_reserve_line_shows_only_in_the_boss_fight() -> void:
	var w := SimTestKit.world()
	SimTestKit.run(w, 30)
	var hud := _hud(w)
	hud.refresh()
	assert_false(hud.reserve_line().visible, "the march refills at once: nothing to tell")
	var fight := BossRefillKit.fight(300, 200)
	hud = _hud(fight)
	hud.refresh()
	assert_true(hud.reserve_line().visible)
	assert_eq(hud.reserve_line().text, "預備隊待命\n緊急增援：可用")


func test_reserve_line_follows_the_wait_the_refill_and_the_spent_reinforcement() -> void:
	var w := BossRefillKit.fight(300, 200)
	var hud := _hud(w)
	BossRefillKit.kill(w, 20)
	hud.refresh()
	assert_string_starts_with(hud.reserve_line().text, "補兵等待 2.0 秒")
	var calm := hud.reserve_line().get_theme_color("font_color")
	BossRefillKit.run(w, BossRefillKit.WAIT_STEPS + BossRefillKit.STEPS_PER_REFILL)
	hud.refresh()
	assert_string_starts_with(hud.reserve_line().text, "補兵中 +15／秒")
	BossRefillKit.wipe(w)
	hud.refresh()
	assert_true(w.boss.rescue_used)
	assert_string_ends_with(hud.reserve_line().text, "緊急增援已用盡：再次全滅即戰敗")
	assert_ne(hud.reserve_line().get_theme_color("font_color"), calm, "the last stand is marked")


func test_reinforcement_banner_shows_how_many_came_every_time() -> void:
	var w := BossRefillKit.fight(30, 40)
	var notices := BossNotices.new()
	add_child_autofree(notices)
	BossRefillKit.wipe(w)
	notices.consume_events(SimTestKit.drain(w))
	assert_eq(notices.banner.text, "緊急增援！ +40", "the number that really came")
	var ev := SimEventBuffer.new()
	ev.push(SimEventBuffer.Kind.BOSS_RESCUE, 0.0, 0.0, 90.0, 0)
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "緊急增援！ +90")


func test_reinforcement_buzz_obeys_the_vibration_setting() -> void:
	var fx := BossFeedback.new()
	add_child_autofree(fx)
	var nodes: Array[Node] = [BattleVfx.new(), SfxPlayer.new(), BattleCamera.new(), BossView.new()]
	for n in nodes:
		add_child_autofree(n)
	var soldiers := EntityRenderer.new()
	add_child_autofree(soldiers)
	soldiers.setup(BoxMesh.new(), Color.BLUE, SoldierStore.CAPACITY, 0.45, false)
	fx.setup(nodes[0] as BattleVfx, nodes[1] as SfxPlayer, nodes[2], nodes[3] as BossView, soldiers)
	fx.bind(BossRefillKit.fight(30, 300))
	Haptics.enabled = false
	# Must not crash, and must not buzz, with the setting off.
	assert_true(fx.on_event(SimEventBuffer.Kind.BOSS_RESCUE, 0.0, 0.0, 90.0, 0), "handled")
	assert_false(Haptics.vibrate(Haptics.RESCUE))
	Haptics.enabled = true
	assert_true(Haptics.vibrate(Haptics.RESCUE))
	assert_lt(Haptics.RESCUE.x, Haptics.BOSS_PHASE.x, "shorter than a phase change")


func test_result_screen_says_why_a_front_wipe_lost_with_a_reserve_left() -> void:
	var w := BossRefillKit.fight(30, 300)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.BOSS, "the reinforcement keeps the run alive")
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	var panel := ResultPanel.new()
	add_child_autofree(panel)
	panel.show_result(w)
	assert_eq(panel.title(), "戰敗")
	assert_string_starts_with(panel.stats(), "前線軍團全滅，緊急增援已用盡\n預備隊剩餘 210 人未能上場")
	assert_string_contains(panel.stats(), "seed %d" % w.run_seed)


func test_result_screen_keeps_the_old_words_when_the_whole_army_fell() -> void:
	var w := BossRefillKit.fight(30, 0)
	BossRefillKit.wipe(w)
	assert_eq(w.phase, SimWorld.Phase.LOST)
	var panel := ResultPanel.new()
	add_child_autofree(panel)
	panel.show_result(w)
	assert_eq(panel.title(), "全軍覆沒")
	assert_false(panel.stats().contains("緊急增援"))
	assert_eq(ResultPanel.title_text(true, false), "勝利")
