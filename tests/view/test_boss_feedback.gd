extends GutTest
## The P4-A2 boss fight on screen: the smash's rectangle is drawn exactly where the sim locked it
## and only while it warns; the boss darkens as it rages; a soldier the reserve put back grows back
## at its real place (only it, never the whole army); notices come once each and the dodge words
## follow BOSS_DODGED. Looks and feel are for the phone list (docs/acceptance/P4A2.md).


func _world(force: int, extra: int = 30) -> SimWorld:
	var o := load("res://tests/sim/test_boss_smash.gd").overrides() as Dictionary
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, extra)
	var input := _forced(force)
	input.skip_to_boss = true
	w.step(input)
	return w


func _forced(force: int, invincible: bool = true) -> SimInput:
	var input := SimTestKit.input(0.0, 0, invincible)
	input.boss_attack = force
	return input


func test_the_rectangle_marks_the_smash_where_the_sim_locked_it() -> void:
	var w := _world(BossAttack.Force.SMASH)
	var view := BossView.new()
	add_child_autofree(view)
	var input := _forced(BossAttack.Force.SMASH)
	var shown := 0
	for k in 1800:
		w.step(input)
		view.render(w, 1.0)
		var warning := (
			w.boss.state == BossSim.State.TELEGRAPH and w.boss.attack_kind == BossAttack.Kind.SMASH
		)
		assert_eq(view.smash_mark.visible, warning)
		assert_false(view.marks.circle.visible, "no circle for a smash")
		assert_false(view.strip.visible, "no strip for a smash")
		if warning:
			shown += 1
			var area := view.smash_mark.area
			assert_almost_eq(area.position.x, w.boss.target_x, 1e-5)
			assert_almost_eq(area.position.z, w.boss.target_z + w.boss.smash_depth * 0.5, 1e-5)
			assert_almost_eq(area.scale.x, w.boss.smash_width, 1e-5)
			assert_almost_eq(area.scale.z, w.boss.smash_depth, 1e-5)
	assert_gt(shown, 30)


func test_the_boss_darkens_as_it_rages() -> void:
	var w := _world(BossAttack.Force.AUTO)
	var calm := BossView.rage_of(w.boss)
	BossSim.damage(SimTestKit.state(w), w.boss.hp * 0.6, 0.0, 0.0)
	var angry := BossView.rage_of(w.boss)
	SimTestKit.state(w).boss_time = 1000.0
	var full := BossView.rage_of(w.boss)
	assert_eq(calm, 0.0)
	assert_gt(angry, calm)
	assert_eq(full, 1.0)


func test_the_fallen_of_a_boss_attack_are_not_replaced_so_nobody_grows_back() -> void:
	# P4-A5: the boss fight refills late and from the rear (BossRefill), not in place.
	var w := _world(BossAttack.Force.SMASH, 299)
	SimTestKit.state(w).reserve_by_type[0] += 50
	var fx := BossFeedback.new()
	add_child_autofree(fx)
	var nodes: Array[Node] = [BattleVfx.new(), SfxPlayer.new(), BattleCamera.new(), BossView.new()]
	for n in nodes:
		add_child_autofree(n)
	var soldiers := EntityRenderer.new()
	add_child_autofree(soldiers)
	soldiers.setup(BoxMesh.new(), Color.BLUE, SoldierStore.CAPACITY, 0.45, false)
	fx.setup(nodes[0] as BattleVfx, nodes[1] as SfxPlayer, nodes[2], nodes[3] as BossView, soldiers)
	fx.bind(w)
	var input := _forced(BossAttack.Force.SMASH, false)
	var knocked := 0
	for k in 1800:
		w.step(input)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			fx.on_event(ev.kind[i], ev.x[i], ev.z[i], ev.value[i], ev.ival[i])
			if ev.kind[i] == SimEventBuffer.Kind.BOSS_SMASH_LANDED:
				knocked = int(ev.value[i])
		fx.tick(1.0 / 60.0)
		if knocked > 0:
			break
	assert_gt(knocked, 0)
	assert_eq(w.soldier_count, 300 - knocked, "the gap stays open")
	assert_eq(w.reserve_count, 50)
	assert_eq(fx.refilling_count(), 0)


func test_notices_come_once_each_and_dodges_follow_the_event() -> void:
	var notices := BossNotices.new()
	add_child_autofree(notices)
	var ev := SimEventBuffer.new()
	ev.push(SimEventBuffer.Kind.BOSS_PHASE_CHANGED, 0.0, 0.0, 0.0, 1)
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "激怒！")
	notices.banner.text = ""
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "", "once a run")
	ev.clear()
	ev.push(SimEventBuffer.Kind.BOSS_PHASE_CHANGED, 0.0, 0.0, 0.0, 2)
	ev.push(SimEventBuffer.Kind.BOSS_ENRAGED, 0.0, 0.0, 0.0, BossSim.Alert.PRESSURE)
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "狂暴！", "no words for the time pressure")
	ev.clear()
	ev.push(SimEventBuffer.Kind.BOSS_ENRAGED, 0.0, 0.0, 0.0, BossSim.Alert.FULL)
	ev.push(SimEventBuffer.Kind.BOSS_DODGED, 0.0, 0.0, 10.0, BossDodge.Result.PERFECT)
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "極限狂暴！")
	assert_eq(notices.dodge.text, "完美閃避！")
	ev.clear()
	ev.push(SimEventBuffer.Kind.BOSS_DODGED, 0.0, 0.0, 10.0, BossDodge.Result.PARTIAL)
	notices.consume_events(ev)
	assert_eq(notices.dodge.text, "部分閃避")
	notices.reset()
	ev.clear()
	ev.push(SimEventBuffer.Kind.BOSS_PHASE_CHANGED, 0.0, 0.0, 0.0, 1)
	notices.consume_events(ev)
	assert_eq(notices.banner.text, "激怒！", "a new run shows them again")


func test_steady_fire_does_not_wash_out_the_rage_colour() -> void:
	var w := _world(BossAttack.Force.AUTO)
	var view := BossView.new()
	add_child_autofree(view)
	SimTestKit.state(w).boss_time = 1000.0
	view.render(w, 1.0)
	for k in 30:
		view.hit_at(w.boss.x, w.boss.z, w)
		view.tick(1.0 / 60.0)
		view.render(w, 1.0)
	var body := view.body.material_override as StandardMaterial3D
	var c := body.albedo_color
	assert_lt(c.g, 0.4, "a hit every frame keeps the body dark red, not white")
	view.flash()
	view.tick(0.0)
	assert_gt(
		(view.body.material_override as StandardMaterial3D).albedo_color.g, 0.8, "a phase flash"
	)


func _notices() -> BossNotices:
	var notices := BossNotices.new()
	add_child_autofree(notices)
	return notices


func _event(kind: int, value: float = 0.0, ival: int = 0) -> SimEventBuffer:
	var ev := SimEventBuffer.new()
	ev.push(kind, 0.0, 0.0, value, ival)
	return ev


## v0.1.7 phone feedback: 「成功迴避！」 stood over 46 fallen soldiers. A dodge that still lost
## soldiers is only partial, says so, and leaves the number to the "-46" over the army.
func test_a_dodge_that_still_lost_soldiers_reads_as_partial_without_a_number() -> void:
	var notices := _notices()
	notices.consume_events(_event(SimEventBuffer.Kind.BOSS_DODGED, 92.0, BossDodge.Result.PARTIAL))
	notices._process(0.0)
	assert_true(notices.dodge.visible)
	assert_eq(notices.dodge.text, "部分閃避")
	assert_false(notices.dodge.text.contains("成功"), "nothing that reads as a clean escape")
	for digit in "0123456789":
		assert_false(notices.dodge.text.contains(digit), "the loss is shown once, over the army")
	var c := notices.dodge.get_theme_color("font_color")
	assert_true(c.r > 0.9 and c.g > 0.7 and c.b < 0.6, "yellow")


func test_a_perfect_dodge_keeps_its_words() -> void:
	var notices := _notices()
	notices.consume_events(_event(SimEventBuffer.Kind.BOSS_DODGED, 92.0, BossDodge.Result.PERFECT))
	assert_eq(notices.dodge.text, "完美閃避！")
	assert_ne(
		notices.dodge.get_theme_color("font_color"),
		BossNotices.DODGE_COLORS[BossDodge.Result.PARTIAL],
		"told apart from the partial dodge by colour too"
	)


func test_no_dodge_event_shows_no_dodge_word() -> void:
	# Too many lost, a lane-wide charge, a cancelled attack, the debug invincibility: the sim sends
	# no BOSS_DODGED (tests/sim/test_boss_dodge.gd), and a landed attack alone shows no word.
	var notices := _notices()
	for kind: int in [
		SimEventBuffer.Kind.BOSS_CHARGE_HIT,
		SimEventBuffer.Kind.BOSS_JUMP_LANDED,
		SimEventBuffer.Kind.BOSS_SMASH_LANDED,
		SimEventBuffer.Kind.BOSS_ATTACK_CANCELLED,
	]:
		notices.consume_events(_event(kind, 46.0))
	notices._process(0.0)
	assert_false(notices.dodge.visible)


func test_the_next_warning_takes_the_last_dodge_word_away() -> void:
	for kind: int in [
		SimEventBuffer.Kind.BOSS_TELEGRAPH,
		SimEventBuffer.Kind.BOSS_JUMP_TELEGRAPH,
		SimEventBuffer.Kind.BOSS_SMASH_TELEGRAPH,
	]:
		var notices := _notices()
		notices.consume_events(
			_event(SimEventBuffer.Kind.BOSS_DODGED, 10.0, BossDodge.Result.PERFECT)
		)
		notices._process(0.1)
		assert_true(notices.dodge.visible)
		notices.consume_events(_event(kind, 0.8))
		notices._process(0.0)
		assert_false(notices.dodge.visible, "it belonged to the attack before")


func test_the_dodge_words_are_large_and_outlined() -> void:
	var notices := _notices()
	assert_gte(notices.dodge.get_theme_font_size("font_size"), 64)
	assert_gte(notices.dodge.get_theme_constant("outline_size"), 14)
