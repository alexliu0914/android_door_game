extends GutTest
## AimStats (P4-A3) counts every hit point the boss loses, the killing blow included (Codex's
## review of PR #8: the boss leaves the field in the step it dies, and that step was skipped), and
## every volley fired at a living boss, the killing step's too.


func test_landed_damage_adds_up_to_the_boss_hit_points() -> void:
	# Fire every step, so the killing step has volleys of its own.
	var o := {"units.units.0.fire_rate": 60.0}
	var w := SimTestKit.world(o, RunConfig.Mode.BATTLE, 1, 20)
	var stats := AimStats.new(SimTestKit.registry(o))
	var input := SimInput.new()
	input.skip_to_boss = true
	input.invincible = true
	var events := SimEventBuffer.new()
	var max_hp := 0.0
	var fired := 0.0
	for k in 6000:
		var before := w.boss.active
		w.step(input)
		input.skip_to_boss = false
		events = w.drain_events(events)
		stats.after_step(w, events)
		if before or w.boss.active:
			# Test rifle: 10 damage, one shot; weapon tier 0, no bonuses.
			fired += 10.0 * events.count_of(SimEventBuffer.Kind.SHOT_FIRED)
		max_hp = maxf(max_hp, w.boss.max_hp)
		if w.phase == SimWorld.Phase.WON:
			break
	assert_eq(w.phase, SimWorld.Phase.WON)
	var result := {}
	stats.add_to(result)
	var landed := 0.0
	for v: float in result["aim_by_state"]["landed"]:
		landed += v
	assert_almost_eq(landed, max_hp, 1.0, "the killing blow counts")
	var side := 0.0
	for v: float in result["aim_by_side"]["landed"]:
		side += v
	assert_almost_eq(side, max_hp, 1.0)
	assert_almost_eq(float(result["aim_launched"]), fired, 0.5, "the killing step's volleys too")
