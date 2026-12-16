extends GutTest
## The P4-A boss on screen: what the player must be able to read with the simple model. The strip
## marks only a charge's warning, the circle only a jump's (from the warning to the landing), the
## body presses down before a charge, crouches before a jump, rises in an arc with its shadow
## shrinking, leans into a strafe, and the landing shakes the camera lightly. Looks and feel are
## for the phone acceptance list (docs/acceptance/P4A.md).


func _boss_world(force: int) -> SimWorld:
	var o := SimTestKit.boss_moves()
	o["units.units.0.damage"] = 0
	o["bosses.bosses.0.first_cooldown"] = 0.3
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 5)
	var input := _forced(force)
	input.skip_to_boss = true
	w.step(input)
	return w


func _forced(force: int) -> SimInput:
	var input := SimTestKit.input(0.0, 0, true)
	input.boss_attack = force
	return input


func _view() -> BossView:
	var view := BossView.new()
	add_child_autofree(view)
	return view


func test_the_circle_marks_a_jump_from_its_warning_to_its_landing() -> void:
	var w := _boss_world(BossAttack.Force.JUMP)
	var view := _view()
	var input := _forced(BossAttack.Force.JUMP)
	var seen := {}
	for k in 600:
		w.step(input)
		view.render(w, 1.0)
		var st := w.boss.state
		var marked := st == BossSim.State.TELEGRAPH or st == BossSim.State.JUMP
		assert_eq(view.marks.circle.visible, marked, "step %d state %d" % [k, st])
		assert_eq(view.marks.rim.visible, marked)
		assert_eq(view.marks.overlay_rim.visible, marked, "the rim is drawn over the army too")
		assert_eq(view.marks.overlay_tint.visible, marked)
		assert_false(view.strip.visible, "no strip for a jump")
		seen[st] = true
		if marked:
			assert_almost_eq(view.marks.circle.position.x, w.boss.target_x, 1e-5)
			assert_almost_eq(view.marks.circle.position.z, w.boss.target_z, 1e-5)
			assert_almost_eq(view.marks.circle.scale.x, w.boss.jump_radius, 1e-5)
	assert_true(seen.has(BossSim.State.JUMP))


func test_the_strip_marks_only_a_charge() -> void:
	var w := _boss_world(BossAttack.Force.CHARGE)
	var view := _view()
	var input := _forced(BossAttack.Force.CHARGE)
	var shown := 0
	for k in 600:
		w.step(input)
		view.render(w, 1.0)
		assert_false(view.marks.circle.visible)
		shown += 1 if view.strip.visible else 0
	assert_gt(shown, 0)


func test_the_body_crouches_before_a_jump_and_rises_in_an_arc() -> void:
	var w := _boss_world(BossAttack.Force.JUMP)
	var view := _view()
	var input := _forced(BossAttack.Force.JUMP)
	var lowest := 1.0
	var highest := 0.0
	var shadow_small := INF
	var shadow_ground := 0.0
	for k in 600:
		w.step(input)
		view.render(w, 1.0)
		if w.boss.state == BossSim.State.TELEGRAPH:
			lowest = minf(lowest, view.rig.scale.y)
		if w.boss.state == BossSim.State.JUMP:
			highest = maxf(highest, view.rig.position.y)
			shadow_small = minf(shadow_small, view.marks.shadow.scale.x)
		elif w.boss.state == BossSim.State.REST:
			shadow_ground = maxf(shadow_ground, view.marks.shadow.scale.x)
		if w.boss.state == BossSim.State.RECOVER:
			break
	assert_lt(lowest, 0.8, "a deep crouch")
	assert_gt(highest, 3.0, "clearly off the ground")
	assert_lt(shadow_small, shadow_ground * 0.8, "the shadow shrinks as it rises")


func test_the_body_presses_down_and_leans_before_a_charge() -> void:
	var w := _boss_world(BossAttack.Force.CHARGE)
	var view := _view()
	var input := _forced(BossAttack.Force.CHARGE)
	var pitch := 0.0
	var lowest := 1.0
	for k in 600:
		w.step(input)
		view.render(w, 1.0)
		if w.boss.state == BossSim.State.TELEGRAPH:
			pitch = maxf(pitch, view.rig.rotation.x)
			lowest = minf(lowest, view.rig.scale.y)
		if w.boss.state == BossSim.State.CHARGE:
			break
	assert_gt(pitch, 0.25)
	assert_lt(lowest, 0.9)


func test_the_body_leans_into_a_strafe() -> void:
	var w := _boss_world(BossAttack.Force.AUTO)
	SimTestKit.state(w).boss_def().first_cooldown = 60.0
	var view := _view()
	var input := _forced(BossAttack.Force.AUTO)
	var leaned := 0
	for k in 900:
		w.step(input)
		view.render(w, 1.0)
		if absf(w.boss.vx) > 1.0:
			assert_eq(signf(view.rig.rotation.z), -signf(w.boss.vx), "tips towards the move")
			leaned += 1
	assert_gt(leaned, 0)


func test_the_pose_is_neutral_without_a_boss() -> void:
	var w := SimTestKit.world()
	var pose := BossPose.of(w.boss, 0.0, 0.0)
	assert_eq(pose.lift, 0.0)
	assert_eq(pose.squash, 0.0)
	var view := _view()
	view.render(w, 1.0)
	assert_false(view.marks.shadow.visible)
	assert_false(view.marks.circle.visible)


func test_the_circle_rim_shows_through_a_large_army() -> void:
	# Phone round 1 of P4-A: soldiers standing on the circle hid it.
	var view := _view()
	for mark in [view.marks.overlay_rim, view.marks.overlay_tint]:
		var m := mark.material_override as StandardMaterial3D
		assert_true(m.no_depth_test, "drawn over the soldiers")
		assert_gt(m.render_priority, (view.marks.rim.material_override as Material).render_priority)
	assert_false(
		(view.marks.circle.material_override as StandardMaterial3D).no_depth_test,
		"the ground disc itself stays under the soldiers"
	)
