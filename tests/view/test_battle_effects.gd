extends GutTest
## Shooting, hit and gate feedback (P2-8, P2-10) and the camera that keeps a big army in view.
## Looks and feel are for the phone acceptance list; here: the effects exist, stay pooled and
## capped, and a 300-soldier formation fits the screen.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")

var _app: BattleApp


func before_each() -> void:
	_app = BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(_app)
	await wait_process_frames(3)


func test_pop_pool_effects_expire_and_the_oldest_is_replaced() -> void:
	var pool := PopPool.new()
	pool.setup(BoxMesh.new(), StandardMaterial3D.new(), 4, 0.0)
	add_child_autofree(pool)
	for i in 3:
		pool.spawn(Vector3.ZERO, Vector3.ZERO, 0.5, Vector2.ONE, 0.0, Color.WHITE)
	pool.update(0.1)
	assert_eq(pool.live_count(), 3)
	for i in 10:
		pool.spawn(Vector3.ZERO, Vector3.ZERO, 0.5, Vector2.ONE, 0.0, Color.WHITE)
	pool.update(0.1)
	assert_eq(pool.live_count(), 4, "a full pool never grows")
	pool.update(1.0)
	assert_eq(pool.live_count(), 0)


func test_a_300_soldier_volley_makes_a_bounded_number_of_muzzle_flashes() -> void:
	var vfx := BattleVfx.new()
	add_child_autofree(vfx)
	for i in 300:
		vfx.muzzle(Vector3(float(i % 14), 0.5, 0.0))
	vfx.update(0.001)
	assert_eq(vfx.live_count(), BattleVfx.MUZZLE_PER_FRAME)
	vfx.update(1.0)
	assert_eq(vfx.live_count(), 0, "flashes are short-lived")


func test_hit_sparks_are_capped_per_frame() -> void:
	var vfx := BattleVfx.new()
	add_child_autofree(vfx)
	for i in 100:
		vfx.hit(0.0, -10.0)
	vfx.update(0.001)
	assert_eq(vfx.live_count(), BattleVfx.SPARK_HITS_PER_FRAME * BattleVfx.SPARKS_PER_HIT)
	vfx.update(0.001)
	for i in 100:
		vfx.hit(0.0, -10.0)
	vfx.update(0.001)
	assert_gt(
		vfx.live_count(),
		BattleVfx.SPARK_HITS_PER_FRAME * BattleVfx.SPARKS_PER_HIT,
		"the cap re-arms"
	)


func test_shot_and_hit_events_produce_effects() -> void:
	var view := _app.get_node("BattleView") as BattleView
	var vfx := _app.get_node("BattleView/Vfx") as BattleVfx
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.SHOT_FIRED, 0.0, 0.0, 1.0, 0)
	events.push(SimEventBuffer.Kind.ENEMY_HIT, 0.0, -8.0, 5.0, 0)
	view.render(1.0, events)
	view.consume_events(events, 0.001)
	assert_gt(vfx.live_count(), 1)


func test_gate_events_shatter_the_gate_and_flash_the_squad() -> void:
	var view := _app.get_node("BattleView") as BattleView
	var vfx := _app.get_node("BattleView/Vfx") as BattleVfx
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.GATE_PASSED, 0.0, 0.0, 12.0, GateEffect.Kind.COUNT)
	view.consume_events(events, 0.001)
	assert_gte(vfx.live_count(), BattleVfx.SHARD_COUNT)
	view.render(1.0)
	var soldiers := _app.get_node("BattleView/Army/Soldiers") as SoldierRenderer
	var flash := SoldierRenderer.CUSTOM_AT
	assert_gt(soldiers.multimesh.buffer[flash], 0.0, "custom data r is the flash")
	assert_lt(soldiers.multimesh.buffer[flash], 0.5, "a tint: the army stays readable")
	for i in 20:
		view.consume_events(SimEventBuffer.new(), 0.05)
	view.render(1.0)
	assert_eq(soldiers.multimesh.buffer[flash], 0.0, "the flash fades out")


func test_soldiers_added_event_drops_in_pillars() -> void:
	var view := _app.get_node("BattleView") as BattleView
	var vfx := _app.get_node("BattleView/Vfx") as BattleVfx
	var events := SimEventBuffer.new()
	var before := vfx.live_count()
	events.push(SimEventBuffer.Kind.SOLDIERS_ADDED, 0.0, 0.0, 2.0, 0)
	events.push(SimEventBuffer.Kind.SOLDIER_LANDED, 1.0, 0.5, 0.0, 0)
	events.push(SimEventBuffer.Kind.SOLDIER_LANDED, -1.0, 0.5, 0.0, 0)
	# No time passes, so no muzzle flash left from the running battle expires in the same call and
	# offsets the count.
	view.consume_events(events, 0.0)
	assert_eq(vfx.live_count() - before, 2 + 1, "one beam per landed soldier, and a ring")


func test_a_newcomer_beyond_the_wall_lands_on_the_lane() -> void:
	var view := _app.get_node("BattleView") as BattleView
	var vfx := _app.get_node("BattleView/Vfx") as BattleVfx
	vfx.update(5.0)
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.SOLDIER_LANDED, 6.5, 0.5, 0.0, 0)
	view.consume_events(events, 0.001)
	var furthest := 0.0
	for pool in vfx.get_children():
		var buffer := (pool as PopPool).multimesh.buffer
		for k in (pool as PopPool).multimesh.instance_count:
			if buffer[k * PopPool.STRIDE + 5] > 0.0:
				furthest = maxf(furthest, absf(buffer[k * PopPool.STRIDE + 3]))
	assert_almost_eq(furthest, _app.world().lane_width * 0.5, 0.001)


func test_landing_pillars_are_capped_per_frame() -> void:
	var view := _app.get_node("BattleView") as BattleView
	var vfx := _app.get_node("BattleView/Vfx") as BattleVfx
	var events := SimEventBuffer.new()
	var before := vfx.live_count()
	for k in BattleVfx.PILLARS_PER_FRAME + 5:
		events.push(SimEventBuffer.Kind.SOLDIER_LANDED, 0.0, 0.5 * k, 0.0, 0)
	# No time passes, so no effect left from the running battle expires in the same call.
	view.consume_events(events, 0.0)
	assert_eq(vfx.live_count() - before, BattleVfx.PILLARS_PER_FRAME)


func test_merged_bullets_are_drawn_heavier_by_sqrt_of_their_count() -> void:
	var r := EntityRenderer.new()
	r.setup(BoxMesh.new(), Color.WHITE, 8, 0.5, true)
	add_child_autofree(r)
	var zeros := PackedFloat32Array([0.0, 0.0, 0.0])
	var counts := PackedInt32Array([1, 4, 1000])
	r.draw(3, zeros, zeros, zeros, zeros, 1.0, PackedFloat32Array(), counts)
	var b := r.multimesh.buffer
	assert_eq(b[0], 1.0, "a single bullet keeps its size")
	assert_eq(b[EntityRenderer.STRIDE], 2.0, "four shots look twice as thick")
	assert_eq(b[EntityRenderer.STRIDE * 2], EntityRenderer.MAX_HEAVY, "but never a wall")
	assert_gt(b[EntityRenderer.STRIDE + 10], 1.0, "and longer")


func test_camera_keeps_a_300_soldier_formation_and_the_far_line_on_screen() -> void:
	_app.get_node("BattleHud").stress_toggled.emit()
	await wait_seconds(3.0)
	var camera := _app.get_node("BattleView/Camera3D") as Camera3D
	var screen := _app.get_viewport().get_visible_rect().size
	var w := _app.world()
	assert_eq(w.soldier_count, 300)
	var worst_y := 0.0
	for i in w.soldier_count:
		var p := camera.unproject_position(Vector3(w.soldier_x[i], 0.0, w.soldier_z[i]))
		worst_y = maxf(worst_y, p.y)
		assert_between(p.x, 0.0, screen.x, "soldier %d inside horizontally" % i)
	assert_lt(worst_y, screen.y * 0.96, "the rear row is on screen")
	var far := camera.unproject_position(Vector3(0.0, 0.0, -40.0))
	assert_between(far.y, 0.0, screen.y * 0.5, "enemies far ahead are still visible")


func test_a_taller_screen_needs_less_pull_and_a_small_squad_none() -> void:
	var camera := _app.get_node("BattleView/Camera3D") as BattleCamera
	assert_eq(camera.pull_for(0.5, 0.5, Vector2(1080, 1920)), 0.0)
	var wide := camera.pull_for(10.5, 3.5, Vector2(1080, 1920))
	var tall := camera.pull_for(10.5, 3.5, Vector2(1080, 2400))
	assert_gt(wide, 0.0)
	assert_gt(tall, 0.0)
	assert_lt(tall, wide)


func test_a_huge_volley_is_thinned_to_max_visible_with_gaps() -> void:
	var r := EntityRenderer.new()
	r.setup(BoxMesh.new(), Color.WHITE, 600, 0.3, true)
	r.max_visible = 200
	add_child_autofree(r)
	var xs := PackedFloat32Array()
	for i in 600:
		xs.append(float(i))
	r.draw(600, xs, xs, xs, xs, 1.0, PackedFloat32Array())
	assert_eq(r.multimesh.visible_instance_count, 200)
	var b := r.multimesh.buffer
	assert_eq(b[3], 0.0, "instance 0 is bullet 0")
	assert_eq(b[EntityRenderer.STRIDE + 3], 3.0, "instance 1 is bullet 3: every third one")
	r.draw(150, xs, xs, xs, xs, 1.0, PackedFloat32Array())
	assert_eq(r.multimesh.visible_instance_count, 150, "below the limit all are drawn")
