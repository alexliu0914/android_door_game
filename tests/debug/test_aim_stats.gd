extends GutTest
## AimStats (P4-A3) counts every hit point the boss loses, the killing blow included (Codex's
## review of PR #8: the boss leaves the field in the step it dies, and that step was skipped).


func test_landed_damage_adds_up_to_the_boss_hit_points() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 20)
	var stats := AimStats.new(SimTestKit.registry())
	var input := SimInput.new()
	input.skip_to_boss = true
	input.invincible = true
	var events := SimEventBuffer.new()
	var max_hp := 0.0
	for k in 6000:
		w.step(input)
		input.skip_to_boss = false
		events = w.drain_events(events)
		stats.after_step(w, events)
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
