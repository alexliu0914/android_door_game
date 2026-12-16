extends GutTest
## The boss, supply crates and sealed gates on screen (P3-3, P3-8, P3-9). Looks and feel are for
## the phone acceptance list; here: the warning strip marks the warned lane only while the boss
## telegraphs, crates and seals show what they hold and how much is left, the events produce
## feedback, and none of it adds nodes during play.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")


func _boss_world() -> SimWorld:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	return w


func _boss_view() -> BossView:
	var view := BossView.new()
	add_child_autofree(view)
	return view


func test_the_warning_strip_shows_only_while_the_boss_telegraphs() -> void:
	var w := _boss_world()
	var view := _boss_view()
	var move := SimTestKit.input(0.02)
	var seen := {}
	for k in 600:
		w.step(move)
		view.render(w, 1.0)
		var telegraph := w.boss.state == BossSim.State.TELEGRAPH
		assert_eq(view.strip.visible, telegraph, "step %d state %d" % [k, w.boss.state])
		seen[w.boss.state] = true
		if telegraph:
			assert_almost_eq(view.strip.position.x, w.boss.target_x, 1e-5, "centred on the line")
			assert_almost_eq(view.strip.scale.x, w.boss.strip_width, 1e-5)
			assert_gt(view.strip.position.z + view.strip.scale.z * 0.5, 0.0, "reaches the squad")
	for state in [BossSim.State.ENTER, BossSim.State.TELEGRAPH, BossSim.State.CHARGE]:
		assert_true(seen.has(state), "the test saw state %d" % state)


func test_the_boss_body_is_drawn_between_its_last_two_positions() -> void:
	var w := _boss_world()
	var view := _boss_view()
	assert_false(view.body.visible)
	SimTestKit.run(w, 10)
	view.render(w, 0.5)
	assert_true(view.body.visible)
	assert_almost_eq(view.rig.position.z, (w.boss.prev_z + w.boss.z) * 0.5, 1e-5)
	assert_eq(view.name_label.text, w.boss.label)


func test_no_boss_is_drawn_before_the_fight() -> void:
	var w := SimTestKit.world()
	var view := _boss_view()
	view.render(w, 1.0)
	assert_false(view.body.visible)
	assert_false(view.strip.visible)


func test_crates_show_their_reward_and_disappear_when_broken() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var crates := SimTestKit.state(w).crates
	crates.add(-2.0, 0.6, -10.0, 100.0, CrateReward.Kind.COUNT, 5.0)
	crates.add(2.0, 0.6, -12.0, 100.0, CrateReward.Kind.SPD, 0.5)
	var view := CrateView.new()
	add_child_autofree(view)
	view.render(w, 1.0)
	assert_eq(view.visible_count(), 2)
	var slots := view.get_children()
	assert_eq((slots[0] as CrateSlot).label.text, "+5")
	assert_eq((slots[1] as CrateSlot).label.text, "SPD +50%")
	assert_almost_eq((slots[0] as CrateSlot).position.x, -2.0, 1e-5)
	crates.hp[0] = 0.0
	w.step(SimInput.new())
	view.render(w, 1.0)
	assert_eq(view.visible_count(), 1)
	assert_eq((slots[0] as CrateSlot).label.text, "SPD +50%", "the slot shows the crate left")
	crates.hp[0] = 0.0
	w.step(SimInput.new())
	view.render(w, 1.0)
	assert_eq(w.crates.count, 0, "both broken")
	assert_eq(view.visible_count(), 0)


func test_crate_text_uses_no_cjk_glyphs() -> void:
	# Label3D has no CJK font in CI (see the gate text test).
	for kind in CrateReward.KIND_COUNT:
		var text := CrateSlot.reward_text(kind, 0.5 if kind != CrateReward.Kind.COUNT else 12.0)
		for k in text.length():
			assert_lt(text.unicode_at(k), 0x2E80, "CJK character in crate text %s" % text)
	assert_eq(CrateSlot.reward_text(CrateReward.Kind.ATK, 0.5), "ATK +50%")


func test_a_sealed_gate_looks_locked_until_its_seal_breaks() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var i := SimTestKit.put_gate(w, GateEffect.Kind.COUNT, 40.0, -20.0)
	var gates := SimTestKit.state(w).gates
	gates.seal_hp[i] = 50.0
	gates.seal_max[i] = 100.0
	var view := GateView.new()
	add_child_autofree(view)
	view.render(w, 1.0)
	var slot := view.get_child(0) as GateSlot
	assert_true(slot.is_sealed())
	assert_eq(slot.caption_label.text, "BREAK")
	assert_eq(slot.value_label.text, "+40", "what the seal guards still shows")
	gates.seal_hp[i] = 0.0
	view.render(w, 1.0)
	assert_false(slot.is_sealed())
	assert_false(slot.caption_label.visible, "a plain count gate once the seal broke")


func test_seal_caption_uses_no_cjk_glyphs() -> void:
	var text := GateText.caption_text(GateEffect.Kind.ATK, false, "", true)
	assert_eq(text, "BREAK ATK")


func test_lane_object_events_give_feedback_but_a_sealed_pass_no_flash() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var view := app.get_node("BattleView") as BattleView
	var vfx := app.get_node("BattleView/Vfx") as BattleVfx
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.GATE_SEALED_PASSED, 0.0, 0.0, 40.0, GateEffect.Kind.COUNT)
	view.consume_events(events, 0.001)
	view.render(1.0)
	var soldiers: EntityRenderer = null
	for child in view.get_children():
		if child is EntityRenderer:
			soldiers = child as EntityRenderer
			break
	assert_eq(soldiers.multimesh.buffer[12], 0.0, "nothing gained, no squad flash")
	assert_gt(vfx.live_count(), 0, "but a dull puff")
	var kinds := [
		SimEventBuffer.Kind.SEAL_BROKEN,
		SimEventBuffer.Kind.CRATE_BROKEN,
	]
	for kind: int in kinds:
		vfx.update(5.0)
		events.clear()
		events.push(kind, 0.0, -10.0, 5.0, 0)
		view.consume_events(events, 0.001)
		assert_gte(vfx.live_count(), 10, "event %d bursts" % kind)
	vfx.update(5.0)
	events.clear()
	events.push(SimEventBuffer.Kind.RUN_ENDED, 0.0, -14.0, 0.0, SimWorld.Phase.WON)
	view.consume_events(events, 0.001)
	assert_gte(vfx.live_count(), BattleVfx.BOSS_SHARDS, "the boss goes down in a big burst")


func test_a_boss_phase_change_holds_the_clock_for_a_moment() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var view := app.get_node("BattleView") as BattleView
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.BOSS_PHASE_CHANGED, 0.0, -14.0, 0.0, 1)
	view.consume_events(events, 0.0)
	assert_true(view.in_hitstop())
	var before := app.world().step_index
	app._process(0.05)
	assert_eq(app.world().step_index, before, "the sim waits during the pause")
	view.consume_events(SimEventBuffer.new(), 0.2)
	assert_false(view.in_hitstop())
	app._process(0.05)
	assert_gt(app.world().step_index, before)


func test_boss_crates_and_seals_add_no_nodes_during_play() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var nodes_before := _count_nodes(app)
	app.get_node("DebugMenu").invincible_toggled.emit(true)
	app.game_speed = 8.0
	await wait_until(func() -> bool: return app.world().crates.count > 0, 20.0)
	assert_gt(app.world().crates.count, 0, "a crate arrived")
	assert_eq(_count_nodes(app), nodes_before, "crates come from the pool")
	app.get_node("DebugMenu").boss_requested.emit()
	var telegraph := func() -> bool: return app.world().boss.state == BossSim.State.TELEGRAPH
	await wait_until(telegraph, 20.0)
	assert_true(app.world().boss.active)
	var boss_view := app.get_node("BattleView/Boss") as BossView
	assert_true(boss_view.strip.visible or boss_view.marks.circle.visible, "a warning is shown")
	assert_eq(_count_nodes(app), nodes_before, "the boss and its marks were there all along")


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n
