extends GutTest
## view/ and ui/ get read-only access to SimWorld (ARCHITECTURE.md section 2): changing what a
## property returns must never change the simulation.


func test_writing_to_returned_arrays_does_not_change_the_world() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	w.step(SimTestKit.input(0.0, 1))
	var before := w.state_hash()
	var xs := w.enemy_x
	xs[0] = 123.0
	w.enemy_hp[0] = 0.0
	w.soldier_hp[0] = 0.0
	w.soldier_x[0] = -4.0
	w.projectile_z.fill(0.0)
	assert_eq(w.state_hash(), before)
	assert_ne(w.enemy_x[0], 123.0)


func test_projectile_visual_count_is_a_copy_and_part_of_the_hash() -> void:
	var w := SimTestKit.world()
	var st := SimTestKit.state(w)
	st.projectiles.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	st.projectiles.add(0, 1.0, 0.0, 20.0, 0.1, 30.0, 10.0)
	st.projectiles.visual_count[1] = 3
	assert_eq(w.projectile_visual_count, PackedInt32Array([1, 3]))
	var before := w.state_hash()
	w.projectile_visual_count.fill(9)
	assert_eq(w.state_hash(), before)
	st.projectiles.visual_count[1] = 4
	assert_ne(w.state_hash(), before, "a merged bullet is different state")


func test_assigning_scalar_properties_is_ignored() -> void:
	var w := SimTestKit.world()
	var before := w.state_hash()
	w.squad_x = 3.0
	w.phase = SimWorld.Phase.LOST
	w.step_index = 99
	assert_eq(w.state_hash(), before)
	assert_eq(w.phase, SimWorld.Phase.RUNNING)


func test_army_numbers_cannot_be_assigned_from_outside() -> void:
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 301)
	var before := w.state_hash()
	w.atk_bonus = 3.0
	w.spd_bonus = 3.0
	w.range_bonus = 3.0
	w.reserve_count = 0
	w.soldier_total = 1
	w.power = 1.0
	assert_eq(w.state_hash(), before)
	assert_eq([w.atk_bonus, w.spd_bonus, w.range_bonus], [0.0, 0.0, 0.0])
	assert_eq([w.reserve_count, w.soldier_total], [2, 302])


func test_run_config_cannot_change_after_creation() -> void:
	var config := RunConfig.new(42, RunConfig.Mode.STRESS, 7)
	config.run_seed = 1
	config.mode = RunConfig.Mode.BATTLE
	config.extra_soldiers = 0
	assert_eq([config.run_seed, config.mode, config.extra_soldiers], [42, RunConfig.Mode.STRESS, 7])


func test_drained_events_belong_to_the_caller() -> void:
	var w := SimTestKit.world({"battle.arena.spawn_z": -9.0, "enemies.enemies.0.speed": 0.0})
	w.step(SimTestKit.input(0.0, 1))
	SimTestKit.run_until(w, func(x: SimWorld) -> bool: return x.kills == 1, 600)
	var mine := SimTestKit.drain(w)
	assert_gt(mine.count, 0)
	mine.clear()
	SimTestKit.run(w, 10)
	assert_eq(w.kills, 1)
	# The world goes on reporting shots (D19) into its own buffer, never into the one it gave away.
	assert_eq(mine.count, 0, "the drained buffer is the caller's")
	var later := SimTestKit.drain(w)
	assert_eq(later.count_of(SimEventBuffer.Kind.ENEMY_KILLED), 0, "the kill was reported once")


func _world_with_a_growth_gate() -> SimWorld:
	var w := SimTestKit.world()
	SimTestKit.put_growth_gate(
		w, GateEffect.Kind.COUNT, -2.0, 2.0, 3, 30.0, -4.0, Vector2(-4.5, 0.0)
	)
	SimTestKit.put_gate(w, GateEffect.Kind.ATK, 0.25, -4.0, Vector2(0.0, 4.5))
	return w


func test_gate_arrays_describe_every_gate_and_are_copies() -> void:
	var w := _world_with_a_growth_gate()
	GateSim.feed(SimTestKit.state(w), 0, 45.0)
	assert_eq(w.gate_count, 2)
	assert_eq(w.gate_effect, PackedInt32Array([GateEffect.Kind.COUNT, GateEffect.Kind.ATK]))
	assert_eq(w.gate_row, PackedInt32Array([0, 0]))
	assert_eq(w.gate_x_min, PackedFloat32Array([-4.5, 0.0]))
	assert_eq(w.gate_x_max, PackedFloat32Array([0.0, 4.5]))
	assert_eq(w.gate_z, PackedFloat32Array([-4.0, -4.0]))
	assert_eq(w.gate_prev_z, PackedFloat32Array([-4.0, -4.0]))
	assert_eq(w.gate_value, PackedFloat32Array([0.0, 0.25]))
	assert_eq(w.gate_is_growth, [true, false] as Array[bool])
	assert_eq(w.gate_level, PackedInt32Array([1, 0]))
	assert_eq(w.gate_levels, PackedInt32Array([3, 1]))
	assert_almost_eq(w.gate_progress[0], 0.5, 1e-5)
	assert_eq(w.gate_progress[1], 1.0, "a plain gate has nothing left to grow")
	var before := w.state_hash()
	w.gate_z.fill(0.0)
	w.gate_row[0] = 7
	w.gate_value[0] = 99.0
	w.gate_level[0] = 2
	w.gate_progress[0] = 0.0
	w.gate_count = 0
	assert_eq(w.state_hash(), before)
	assert_eq(w.gate_count, 2)


func test_gate_state_is_part_of_the_state_hash() -> void:
	var a := _world_with_a_growth_gate()
	var b := _world_with_a_growth_gate()
	assert_eq(a.state_hash(), b.state_hash())
	GateSim.feed(SimTestKit.state(b), 0, 1.0)
	assert_ne(a.state_hash(), b.state_hash(), "damage")
	var c := _world_with_a_growth_gate()
	SimTestKit.state(c).gates.step[0] = 3.0
	assert_ne(a.state_hash(), c.state_hash(), "step")
	var f := _world_with_a_growth_gate()
	SimTestKit.state(f).gates.level_hp[0] = 31.0
	assert_ne(a.state_hash(), f.state_hash(), "level_hp")
	var h := _world_with_a_growth_gate()
	SimTestKit.state(h).gates.base[0] = -3.0
	assert_ne(a.state_hash(), h.state_hash(), "base")
	var j := _world_with_a_growth_gate()
	SimTestKit.state(j).gates.levels[0] = 4
	assert_ne(a.state_hash(), j.state_hash(), "levels")
	var d := _world_with_a_growth_gate()
	SimTestKit.state(d).level_time += 1.0
	assert_ne(a.state_hash(), d.state_hash(), "level time")
	var e := _world_with_a_growth_gate()
	SimTestKit.state(e).gate_rows_spawned += 1
	assert_ne(a.state_hash(), e.state_hash(), "rows spawned")
