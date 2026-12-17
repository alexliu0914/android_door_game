extends GutTest
## P4-A3 presentation (ARCHITECTURE.md 4.16): bullets are drawn along their slanted flight,
## soldiers face their boss-fight aim and turn smoothly, muzzle flashes point along the shot, and
## the soldier placeholder shows which way is its front.


func _renderer(capacity: int) -> EntityRenderer:
	var r := EntityRenderer.new()
	r.setup(BoxMesh.new(), Color.WHITE, capacity, 0.5, true)
	add_child_autofree(r)
	return r


## Where instance `slot`'s basis sends the local vector v (x, z only).
static func _apply(b: PackedFloat32Array, slot: int, v: Vector3) -> Vector2:
	var o := slot * EntityRenderer.STRIDE
	return Vector2(b[o] * v.x + b[o + 2] * v.z, b[o + 8] * v.x + b[o + 10] * v.z)


func test_a_slanted_bullet_is_drawn_along_its_flight() -> void:
	var r := _renderer(4)
	var zeros := PackedFloat32Array([0.0, 0.0])
	r.drifts = PackedFloat32Array([0.0, 0.5])
	r.draw(2, zeros, zeros, zeros, zeros, 1.0, PackedFloat32Array(), PackedInt32Array([1, 4]))
	var b := r.multimesh.buffer
	assert_eq(_apply(b, 0, Vector3(0, 0, -1)), Vector2(0.0, -1.0), "straight stays straight")
	var nose := _apply(b, 1, Vector3(0, 0, -1))
	var flight := Vector2(0.5, -1.0).normalized()
	assert_almost_eq(nose.normalized().dot(flight), 1.0, 1e-5, "nose along (drift, -1)")
	assert_almost_eq(nose.length(), 1.0 + (2.0 - 1.0) * 0.8, 1e-4, "length kept")
	assert_almost_eq(_apply(b, 1, Vector3(1, 0, 0)).length(), 2.0, 1e-4, "width kept")
	r.drifts = PackedFloat32Array([0.0, 0.0])
	r.draw(2, zeros, zeros, zeros, zeros, 1.0, PackedFloat32Array(), PackedInt32Array([1, 4]))
	b = r.multimesh.buffer
	assert_eq(b[EntityRenderer.STRIDE + 2], 0.0, "turned back")
	assert_eq(b[EntityRenderer.STRIDE + 8], 0.0)


func test_unturned_draws_keep_the_old_buffer() -> void:
	var r := _renderer(2)
	var zeros := PackedFloat32Array([0.0])
	r.draw(1, zeros, zeros, zeros, zeros, 1.0, PackedFloat32Array(), PackedInt32Array([4]))
	var b := r.multimesh.buffer
	assert_eq([b[0], b[2], b[5], b[8]], [2.0, 0.0, 2.0, 0.0])
	assert_almost_eq(b[10], 1.8, 1e-6)


func _aim_world() -> SimWorld:
	var w := SimTestKit.world(
		{"battle.boss_aim.max_deg": 20.0, "units.units.0.damage": 0}, RunConfig.Mode.BATTLE, 1, 30
	)
	var go := SimInput.new()
	go.skip_to_boss = true
	w.step(go)
	SimTestKit.state(w).boss_z = -8.0
	return w


func test_soldiers_face_the_boss_and_turn_in_smoothly() -> void:
	var w := SimTestKit.world({"battle.boss_aim.max_deg": 20.0}, RunConfig.Mode.BATTLE, 1, 30)
	var aim := SquadAim.new()
	assert_true(aim.update(w, 0.016).is_empty(), "no boss: nobody turns")
	w = _aim_world()
	var st := SimTestKit.state(w)
	st.boss_x = 3.0
	var first := aim.update(w, 0.016).duplicate()
	var limit := w.boss_aim_limit
	var widest := 0.0
	for d in first:
		widest = maxf(widest, absf(d))
	assert_gt(widest, 0.0, "starts turning")
	assert_lt(widest, limit * 0.2, "but only a little in the first frame")
	var settled := PackedFloat32Array()
	for k in 90:
		settled = aim.update(w, 0.016)
	var xs := w.soldier_x
	var zs := w.soldier_z
	for i in w.soldier_count:
		assert_almost_eq(settled[i], BossAim.drift(xs[i], zs[i], 3.0, w.boss.z, limit), 1e-3)


func test_a_jumping_boss_does_not_snap_the_army_round() -> void:
	var w := _aim_world()
	var st := SimTestKit.state(w)
	var aim := SquadAim.new()
	for k in 90:
		aim.update(w, 0.016)
	var before := aim.update(w, 0.016).duplicate()
	st.boss_x = -4.0
	var after := aim.update(w, 0.016)
	for i in before.size():
		assert_lt(absf(after[i] - before[i]), w.boss_aim_limit * 0.5, "soldier %d" % i)


func test_bodies_turn_back_after_the_boss_dies_and_reset_at_once() -> void:
	var w := _aim_world()
	var st := SimTestKit.state(w)
	st.boss_x = 3.0
	var aim := SquadAim.new()
	for k in 90:
		aim.update(w, 0.016)
	st.boss_hp = 0.0
	assert_false(aim.update(w, 0.016).is_empty(), "eases back, no snap")
	for k in 30:
		aim.update(w, 0.016)
	assert_true(aim.update(w, 0.016).is_empty(), "straight again")
	st.boss_hp = 100.0
	for k in 90:
		aim.update(w, 0.016)
	aim.reset()
	assert_true(aim.drifts.is_empty(), "a restart starts straight")


func test_a_muzzle_flash_points_along_the_shot() -> void:
	var pool := PopPool.new()
	add_child_autofree(pool)
	pool.setup(BoxMesh.new(), StandardMaterial3D.new(), 2, 0.0)
	pool.spawn(Vector3.ZERO, Vector3.ZERO, 1.0, Vector2(1.0, 1.0), 1.0, Color.WHITE, 0.5)
	pool.update(0.01)
	var b := pool.multimesh.buffer
	var nose := Vector2(-b[2], -b[10])
	assert_almost_eq(nose.normalized().dot(Vector2(0.5, -1.0).normalized()), 1.0, 1e-5)
	pool.update(2.0)
	b = pool.multimesh.buffer
	assert_eq([b[0], b[2], b[5], b[8], b[10]], [0.0, 0.0, 0.0, 0.0, 0.0], "spent slots vanish")


func test_the_soldier_has_a_front() -> void:
	var mesh := SoldierMesh.build()
	var box := mesh.get_aabb()
	assert_lt(box.position.z, -SoldierMesh.BODY.z * 0.5 - 0.1, "the barrel sticks out in front")
	assert_almost_eq(box.end.z, SoldierMesh.BODY.z * 0.5, 1e-4, "nothing behind")
	var arrays := mesh.surface_get_arrays(0)
	var uv := arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var shades := {}
	for v in uv:
		shades[v.x] = true
	assert_eq(shades.size(), 2, "body at 1, barrel darker")
