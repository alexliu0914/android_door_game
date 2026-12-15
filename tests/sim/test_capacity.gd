extends GutTest
## Store capacities (ARCHITECTURE.md 4.3): nothing is silently dropped when a store is full.


func test_soldier_store_refuses_beyond_capacity() -> void:
	var store := SoldierStore.new()
	for i in SoldierStore.CAPACITY:
		assert_eq(store.add(0, 0.0, 0.0, 0.0, 0.0, 100.0), i)
	assert_eq(store.add(0, 0.0, 0.0, 0.0, 0.0, 100.0), -1)
	assert_eq(store.count, SoldierStore.CAPACITY)


func test_soldiers_beyond_capacity_go_to_the_reserve() -> void:
	# 1 from data plus 302 from a start bonus: 300 on the field, 3 waiting.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 302)
	assert_eq(w.soldier_count, SoldierStore.CAPACITY)
	assert_eq(w.reserve_count, 3)


func test_reserve_keeps_the_run_alive() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 300)
	assert_eq(w.reserve_count, 1)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_enemy_spawns_beyond_capacity_are_deferred_not_dropped() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.damage": 0,
				"enemies.enemies.0.melee_dps": 0,
				"battle.arena.despawn_z": 2.0,
				"battle.stress.soldiers": 4,
			}
		)
	)
	var wanted := EnemyStore.CAPACITY + 100
	# Squad 4 m aside, so the enemies walk past and despawn instead of piling up on it.
	w.step(SimTestKit.input(4.0, wanted))
	assert_eq(w.enemy_count, EnemyStore.CAPACITY)
	assert_eq(w.pending_spawns, 100)
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.pending_spawns == 0, 3000)
	assert_eq(w.pending_spawns, 0)
	assert_eq(w.enemies_spawned, wanted)
	assert_lte(w.enemy_count, EnemyStore.CAPACITY)


func test_full_projectile_store_merges_or_holds_fire_and_resumes() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"units.units.0.fire_rate": 30.0,
				"units.units.0.range": 40.0,
				"units.units.0.projectile_speed": 2.0,
				"units.units.0.damage": 0,
				# Merging off in practice, so the store really fills (it is the store being full
				# that this test is about; test_volley.gd covers merging itself).
				"battle.volley.merge_threshold": ProjectileStore.CAPACITY,
				"battle.arena.spawn_z": -20.0,
				"enemies.enemies.0.speed": 0.0,
				"enemies.enemies.0.radius": 3.0,
			},
			RunConfig.Mode.BATTLE,
			1,
			299
		)
	)
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run(w, SimTestKit.seconds(1.0))
	assert_eq(w.projectile_count, ProjectileStore.CAPACITY)
	assert_gt(w.projectile_overflow, 0, "soldiers that found the store full must be counted")
	var shots_in_flight := 0
	for n in w.projectile_visual_count:
		shots_in_flight += n
	assert_eq(w.shots_fired, shots_in_flight, "every counted shot is inside a live projectile")
	# Projectiles reach the enemy (about 17 m at 2 m/s) and free room; firing resumes.
	SimTestKit.run(w, SimTestKit.seconds(10.0))
	assert_gt(w.shots_fired, ProjectileStore.CAPACITY)
	assert_lte(w.projectile_count, ProjectileStore.CAPACITY)


func test_event_buffer_counts_what_it_cannot_hold() -> void:
	var buffer := SimEventBuffer.new()
	for i in SimEventBuffer.CAPACITY + 5:
		buffer.push(SimEventBuffer.Kind.ENEMY_HIT, 0.0, 0.0, 1.0, 0)
	assert_eq(buffer.count, SimEventBuffer.CAPACITY)
	assert_eq(buffer.dropped, 5)
