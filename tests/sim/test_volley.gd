extends GutTest
## Volley merging (ARCHITECTURE.md 4.9): shots of one unit type fired into one enemy column in
## one step beyond volley.merge_threshold add their damage to the last bullet of that cell.


func test_a_new_projectile_is_a_single_shot() -> void:
	var p := ProjectileStore.new()
	var i := p.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	assert_eq(p.visual_count[i], 1)


func test_visual_count_moves_with_its_projectile_on_remove() -> void:
	var p := ProjectileStore.new()
	p.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	var last := p.add(0, 1.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	p.visual_count[last] = 5
	p.remove(0)
	assert_eq(p.count, 1)
	assert_eq(p.visual_count[0], 5)


## Test units: 0 rifle (10 damage, 1 shot, range 10), 1 guard (5 damage, range 5), 2 heavy
## (8 damage, 2 shots, range 8). Soldiers stand at z = 0; one unkillable enemy waits at
## (0, -4), inside everyone's range, so every soldier fires on its first step. Column 9 of the
## 0.5 m enemy grid holds x in [0, 0.5).
func _volley(shooters: Array, threshold: int = 3, extra: Dictionary = {}) -> SimState:
	var o := {"battle.volley.merge_threshold": threshold, "enemies.enemies.0.hp": 1000000.0}
	o.merge(extra, true)
	var s := SimState.new(RunConfig.new(1, RunConfig.Mode.BATTLE, 0), SimTestKit.registry(o))
	for shooter: Vector2 in shooters:
		s.soldiers.add(int(shooter.y), shooter.x, 0.0, shooter.x, 0.0, 100.0)
	s.enemies.add(0, 0.0, -4.0, 1000000.0)
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	return s


func _same_column(n: int, type: int = 0) -> Array:
	var shooters := []
	for k in n:
		shooters.append(Vector2(0.04 * k, type))
	return shooters


func _visual_total(s: SimState) -> int:
	var total := 0
	for i in s.projectiles.count:
		total += s.projectiles.visual_count[i]
	return total


func test_shooters_in_one_column_spawn_up_to_the_threshold_and_merge_the_rest() -> void:
	var s := _volley(_same_column(7))
	WeaponSim.run(s)
	var p := s.projectiles
	assert_eq(p.count, 3)
	assert_eq(_visual_total(s), 7, "every shot is still counted")
	assert_eq(p.visual_count[0] + p.visual_count[1], 2, "the first shots stand alone")
	assert_eq(p.visual_count[2], 5, "the rest joined the last bullet")
	assert_almost_eq(p.damage[2], 50.0, 1e-4)
	assert_eq(s.shots_fired, 7)
	assert_eq(s.projectile_overflow, 0)


func test_fewer_shooters_than_the_threshold_do_not_merge() -> void:
	var s := _volley(_same_column(2))
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2)
	assert_eq(_visual_total(s), 2)


func test_different_columns_never_merge() -> void:
	var s := _volley([Vector2(0.0, 0), Vector2(0.1, 0), Vector2(0.6, 0), Vector2(0.7, 0)], 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2)
	assert_eq(s.projectiles.visual_count[0], 2)
	assert_eq(s.projectiles.visual_count[1], 2)
	assert_ne(s.projectiles.pos_x[0], s.projectiles.pos_x[1])
	assert_almost_eq(s.projectiles.damage[0], 20.0, 1e-4)


func test_different_unit_types_never_merge() -> void:
	var s := _volley([Vector2(0.0, 0), Vector2(0.1, 1), Vector2(0.2, 0), Vector2(0.3, 1)], 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2)
	assert_eq([s.projectiles.type_id[0], s.projectiles.type_id[1]], [0, 1])
	assert_almost_eq(s.projectiles.damage[0], 20.0, 1e-4)
	assert_almost_eq(s.projectiles.damage[1], 10.0, 1e-4)


func test_every_shot_of_a_multi_shot_unit_counts() -> void:
	var s := _volley(_same_column(2, 2), 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 1)
	assert_eq(s.projectiles.visual_count[0], 4)
	assert_almost_eq(s.projectiles.damage[0], 32.0, 1e-4)
	assert_eq(s.shots_fired, 4)


func test_a_merged_bullet_carries_the_bonuses_of_every_shot() -> void:
	var s := _volley(_same_column(4), 1)
	s.atk_bonus = 0.5
	WeaponSim.run(s)
	assert_almost_eq(s.projectiles.damage[0], 60.0, 1e-3)


func test_the_next_step_starts_a_fresh_volley() -> void:
	var s := _volley(_same_column(4), 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 1)
	for i in s.soldiers.count:
		s.soldiers.fire_timer[i] = 0.0
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2, "the old bullet is not a merge target any more")
	assert_eq(_visual_total(s), 8)


func _fill(s: SimState, n: int) -> void:
	# Out of reach of the soldiers' column, so they are only here to occupy the store.
	for k in n:
		s.projectiles.add(0, 4.0, 0.0, 20.0, 0.1, 1.0, 10.0)


func test_a_full_store_merges_into_the_bullet_of_the_same_cell() -> void:
	var s := _volley(_same_column(3))
	_fill(s, ProjectileStore.CAPACITY - 1)
	WeaponSim.run(s)
	var p := s.projectiles
	assert_eq(p.count, ProjectileStore.CAPACITY)
	assert_eq(p.visual_count[p.count - 1], 3, "below the threshold, but the store left no room")
	assert_almost_eq(p.damage[p.count - 1], 30.0, 1e-4)
	assert_eq(s.shots_fired, 3)
	assert_eq(s.projectile_overflow, 0)


func test_a_full_store_holds_fire_when_the_cell_has_no_bullet() -> void:
	var s := _volley([Vector2(0.0, 0), Vector2(0.1, 0)])
	_fill(s, ProjectileStore.CAPACITY)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, ProjectileStore.CAPACITY)
	assert_eq(s.projectile_overflow, 2)
	assert_eq(s.shots_fired, 0)
	assert_eq(s.soldiers.fire_timer[0], 0.0, "ready to fire as soon as there is room")


func test_a_full_store_merges_only_for_cells_that_already_shot() -> void:
	# Column 9 gets the last free slot, column 10 has nothing to merge into, then column 9 again.
	var s := _volley([Vector2(0.0, 0), Vector2(0.6, 0), Vector2(0.1, 0)])
	_fill(s, ProjectileStore.CAPACITY - 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, ProjectileStore.CAPACITY)
	assert_eq(s.projectiles.visual_count[ProjectileStore.CAPACITY - 1], 2)
	assert_eq(s.projectile_overflow, 1)
	assert_eq(s.shots_fired, 2)


func test_shot_fired_event_per_firing_soldier_merged_or_not() -> void:
	var s := _volley([Vector2(0.0, 0), Vector2(0.1, 0), Vector2(0.2, 2), Vector2(0.3, 2)], 1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 2, "merged down to one bullet per type")
	var ev := s.events
	assert_eq(ev.count_of(SimEventBuffer.Kind.SHOT_FIRED), 4, "a two-shot soldier is one flash")
	for k in ev.count:
		assert_eq(ev.value[k], 0.0, "no boss: the aim is straight (P4-A3)")
	assert_eq([ev.ival[0], ev.ival[1], ev.ival[2], ev.ival[3]], [0, 0, 2, 2])
	assert_almost_eq(ev.x[2], 0.2, 1e-5)
	assert_almost_eq(ev.z[2], 0.0, 1e-5)


func test_no_shot_event_for_a_soldier_that_holds_fire() -> void:
	var s := _volley([Vector2(0.0, 0)])
	_fill(s, ProjectileStore.CAPACITY)
	WeaponSim.run(s)
	assert_eq(s.events.count_of(SimEventBuffer.Kind.SHOT_FIRED), 0)


## Fires from many soldiers for 40 steps, then lets everything in flight land. Returns the
## damage the enemy took and the most bullets ever alive at once.
func _total_damage(threshold: int) -> Vector2:
	var shooters := _same_column(8)
	for k in 8:
		shooters.append(Vector2(-0.04 * k - 0.04, 0))
	var s := _volley(shooters, threshold)
	var peak := 0
	for k in 40:
		WeaponSim.run(s)
		peak = maxi(peak, s.projectiles.count)
		ProjectileSim.run(s)
	s.soldiers.count = 0
	for k in 100:
		ProjectileSim.run(s)
	assert_eq(s.projectiles.count, 0)
	return Vector2(1000000.0 - s.enemies.hp[0], peak)


func test_merging_conserves_the_damage_the_target_takes() -> void:
	var merged := _total_damage(1)
	var plain := _total_damage(ProjectileStore.CAPACITY)
	assert_gt(plain.x, 0.0)
	assert_almost_eq(merged.x, plain.x, 1e-2)
	assert_lt(merged.y, plain.y, "merging really did cut the bullet count")


func _growth_gate_world(threshold: int) -> SimState:
	var s := _volley(_same_column(6), threshold, {})
	s.enemies.pos_z[0] = -6.0
	s.enemy_grid.rebuild(s.enemies.pos_x, s.enemies.pos_z, s.enemies.count)
	s.gates.add(0, GateEffect.Kind.COUNT, -4.5, 4.5, -2.0, -2.0, 2.0, 5, 20.0)
	return s


func test_a_merged_bullet_raises_a_growth_gate_by_several_levels() -> void:
	var s := _growth_gate_world(1)
	WeaponSim.run(s)
	assert_eq(s.projectiles.count, 1)
	assert_almost_eq(s.projectiles.damage[0], 60.0, 1e-4)
	for k in 20:
		ProjectileSim.run(s)
	assert_eq(s.projectiles.count, 0)
	assert_eq(s.gates.level[0], 3, "60 damage at 20 per level")
	assert_eq(s.events.count_of(SimEventBuffer.Kind.GATE_GREW), 1, "one tick for the one bullet")
	assert_eq(s.enemies.hp[0], 1000000.0, "the gate ate it, nothing reached the enemy")


func test_growth_gate_levels_do_not_depend_on_merging() -> void:
	var plain := _growth_gate_world(ProjectileStore.CAPACITY)
	WeaponSim.run(plain)
	for k in 20:
		ProjectileSim.run(plain)
	assert_eq(plain.gates.level[0], 3)
