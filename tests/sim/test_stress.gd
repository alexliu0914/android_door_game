extends GutTest
## STRESS mode keeps the entity counts at the targets in battle.json while it runs.


func test_stress_mode_holds_its_targets() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.STRESS)
	assert_eq(w.soldier_count, 40)
	for k in 300:
		w.step(SimInput.new())
		if k > 0:
			assert_eq(w.soldier_count, 40, "soldiers are invincible in the stress scenario")
			assert_eq(w.enemy_count, 60)
			assert_gte(w.projectile_count, 100)
	assert_gt(w.kills, 0, "enemies must still die so spawning churns")


func test_real_stress_data_reaches_its_targets() -> void:
	var registry := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(1, RunConfig.Mode.STRESS), registry)
	SimTestKit.run(w, 30)
	assert_eq(w.soldier_count, registry.battle.stress_soldiers)
	assert_eq(w.enemy_count, registry.battle.stress_enemies)
	assert_gte(w.projectile_count, registry.battle.stress_projectiles)
