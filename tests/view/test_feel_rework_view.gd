extends GutTest
## The view side of the P3 feel rework (D23): bullet looks by weapon tier, barrels, spike traps,
## explosions, the golden gate ring and the low camera. Looks and feel are for the phone
## acceptance list; here: what the sim reports reaches the screen, and nothing adds nodes.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")


func test_each_bullet_look_gets_its_own_colour_and_the_beam_is_the_longest() -> void:
	var r := EntityRenderer.new()
	r.setup(BoxMesh.new(), Color.WHITE, 8, 0.5, true)
	add_child_autofree(r)
	var zeros := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var ones := PackedInt32Array([1, 1, 1, 1])
	var looks := PackedInt32Array([0, 1, 2, 3])
	r.draw(4, zeros, zeros, zeros, zeros, 1.0, PackedFloat32Array(), ones, looks)
	var b := r.multimesh.buffer
	var colours: Array[Color] = []
	for i in 4:
		var o := i * EntityRenderer.STRIDE
		colours.append(Color(b[o + 13], b[o + 14], b[o + 15]))
		assert_eq(colours[i], EntityRenderer.LOOK_COLORS[i], "look %d colour in custom data" % i)
	for i in 4:
		for k in range(i + 1, 4):
			assert_ne(colours[i], colours[k], "looks %d and %d differ" % [i, k])
	assert_gt(colours[0].r, colours[0].b, "tier 0 is orange")
	assert_gt(colours[3].b, colours[3].r, "the top tier is blue")
	var length_0 := b[10]
	var length_3 := b[3 * EntityRenderer.STRIDE + 10]
	# D24 shortened the beams (5 x to 3 x) so a full volley no longer hides its targets.
	assert_gt(length_3, length_0 * 2.5, "the laser is still a long beam")
	assert_gt(b[3 * EntityRenderer.STRIDE], b[0], "and wider")


func test_bullets_fired_at_a_higher_weapon_tier_are_drawn_in_its_look() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	SimTestKit.state(app.world()).weapon_tier = 3
	var w := app.world()
	await wait_until(func() -> bool: return w.projectile_count > 0, 5.0)
	await wait_until(func() -> bool: return w.projectile_look.has(w.weapon_look), 5.0)
	assert_eq(w.weapon_look, 3)
	var bullets := _renderers(app)[2]
	var looks := w.projectile_look
	var b := bullets.multimesh.buffer
	for i in mini(looks.size(), bullets.multimesh.visible_instance_count):
		var o := i * EntityRenderer.STRIDE
		var want := EntityRenderer.LOOK_COLORS[looks[i]]
		assert_almost_eq(b[o + 15], want.b, 1e-4, "bullet %d drawn in look %d" % [i, looks[i]])


func test_barrels_are_as_wide_as_the_sim_says_and_explosive_ones_stand_out() -> void:
	var w := SimTestKit.world({"units.units.0.damage": 0})
	var crates := SimTestKit.state(w).crates
	crates.add(-3.0, 0.75, -10.0, 12.0, CrateReward.Kind.NONE, 0.0)
	crates.add(0.0, 1.5, -10.0, 40.0, CrateReward.Kind.WEAPON, 0.0)
	var hot := crates.add(3.0, 0.75, -10.0, 9.0, CrateReward.Kind.NONE, 0.0)
	crates.explosive[hot] = 1
	var view := CrateView.new()
	add_child_autofree(view)
	view.render(w, 1.0)
	var slots: Array[CrateSlot] = []
	for child in view.get_children():
		slots.append(child as CrateSlot)
	var depth := w.crates.depth
	assert_almost_eq(slots[0].body_size().x, 1.5 - CrateSlot.SEAM, 1e-5, "sized by half_width")
	assert_almost_eq(slots[1].body_size().x, 3.0 - CrateSlot.SEAM, 1e-5, "a wider barrel")
	assert_almost_eq(slots[0].body_size().z, depth, 1e-5)
	assert_false(slots[0].is_explosive())
	assert_true(slots[2].is_explosive(), "the explosive barrel is marked")
	assert_eq(slots[0].label.text, "12", "a plain barrel shows its hit points")
	assert_eq(slots[1].label.text, "GUN UP", "a reward barrel says what it gives")
	crates.hp[0] = 7.4
	view.render(w, 1.0)
	assert_eq(slots[0].label.text, "8", "hit points count down as it is shot")


func test_an_explosion_bursts_at_its_radius_without_adding_nodes() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var view := app.get_node("BattleView") as BattleView
	var vfx := app.get_node("BattleView/Vfx") as BattleVfx
	var nodes_before := _count_nodes(app)
	vfx.update(5.0)
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.EXPLOSION, 1.0, -8.0, 2.5, 0)
	view.consume_events(events, 0.001)
	assert_gte(vfx.live_count(), BattleVfx.EXPLOSION_SHARDS, "a fireball, a ring and debris")
	events.clear()
	for k in BattleVfx.EXPLOSIONS_PER_FRAME + 4:
		events.push(SimEventBuffer.Kind.EXPLOSION, 0.5 * k, -8.0, 2.5, 0)
	vfx.update(5.0)
	view.consume_events(events, 0.001)
	var most := BattleVfx.EXPLOSIONS_PER_FRAME * (BattleVfx.EXPLOSION_SHARDS + 2)
	assert_lte(vfx.live_count(), most, "a chain reaction is capped per frame")
	assert_eq(_count_nodes(app), nodes_before, "explosions come from the pools")


func test_spike_traps_show_raised_and_lowered_spikes_as_the_sim_says() -> void:
	var w := SimTestKit.world()
	var hazards := SimTestKit.state(w).hazards
	var period := 2.0
	var on := period * DataRegistry.load_dir().obstacles.spike_on_fraction
	hazards.add(-3.0, -1.0, -12.0, 0.0, 0.0)
	hazards.add(0.5, 3.5, -12.0, period, 0.0)
	hazards.add(-1.0, 1.0, -16.0, period, on + 0.1)
	var view := HazardView.new()
	add_child_autofree(view)
	view.render(w, 1.0)
	assert_eq(view.visible_count(), 3)
	var active := w.hazards.active
	assert_eq(active, [true, true, false] as Array[bool], "the test set the traps up right")
	for i in 3:
		assert_eq(view.slot(i).is_raised(), active[i], "trap %d" % i)
	assert_almost_eq(view.slot(1).plate_size(), Vector2(3.0, w.hazards.depth), Vector2.ONE * 1e-5)
	assert_gt(view.slot(1).spike_count(), view.slot(0).spike_count(), "a wider trap, more spikes")
	assert_almost_eq(view.slot(1).position.x, 2.0, 1e-5, "centred on the trap")
	SimTestKit.run(w, SimTestKit.seconds(on + 0.05))
	view.render(w, 1.0)
	assert_eq(w.hazards.active[1], false, "the cycling trap went down")
	assert_false(view.slot(1).is_raised())
	assert_true(view.slot(0).is_raised(), "a static trap stays up")


func test_spike_traps_and_their_hits_add_no_nodes_during_play() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var nodes_before := _count_nodes(app)
	var vfx := app.get_node("BattleView/Vfx") as BattleVfx
	var hazards := SimTestKit.state(app.world()).hazards
	for k in HazardStore.CAPACITY:
		hazards.add(-4.0 + k, -3.5 + k, -6.0 - 2.0 * k, 1.0, 0.1 * k)
	await wait_process_frames(5)
	var view := app.get_node("BattleView/Hazards") as HazardView
	assert_eq(view.visible_count(), mini(app.world().hazards.count, HazardStore.CAPACITY))
	vfx.update(5.0)
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.SPIKE_HIT, 0.0, -2.0, 3.0, 0)
	(app.get_node("BattleView") as BattleView).consume_events(events, 0.001)
	assert_gte(vfx.live_count(), BattleVfx.SPIKE_SHARDS, "a red spray")
	assert_eq(_count_nodes(app), nodes_before, "traps and sprays come from the pools")


func test_a_golden_ring_spreads_around_the_squad_only_for_a_gain() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var view := app.get_node("BattleView") as BattleView
	var vfx := app.get_node("BattleView/Vfx") as BattleVfx
	var passes := [
		[GateEffect.Kind.COUNT, -12.0, 0],
		[GateEffect.Kind.MULTIPLY, 1.0, 0],
		[GateEffect.Kind.COUNT, 0.0, 0],
		[GateEffect.Kind.ATK, 0.2, 1],
		[GateEffect.Kind.COUNT, 50.0, 2],
		[GateEffect.Kind.MULTIPLY, 2.0, 2],
	]
	for p: Array in passes:
		vfx.update(5.0)
		var events := SimEventBuffer.new()
		events.push(SimEventBuffer.Kind.GATE_PASSED, 0.0, -1.0, p[1], p[0])
		view.consume_events(events, 0.001)
		assert_eq(vfx.gold_live_count(), p[2], "gate kind %d value %s" % [p[0], p[1]])


func test_a_big_gain_is_a_multiplier_or_soldiers_that_double_the_army() -> void:
	assert_true(BattleView.is_big_gain(GateEffect.Kind.MULTIPLY, 1.5, 30))
	assert_true(BattleView.is_big_gain(GateEffect.Kind.COUNT, 3.0, 4), "1 + 3 more than doubles")
	assert_false(BattleView.is_big_gain(GateEffect.Kind.COUNT, 3.0, 40))
	assert_true(BattleView.is_big_gain(GateEffect.Kind.COUNT, BattleView.BIG_GAIN_SOLDIERS, 200))
	assert_false(BattleView.is_big_gain(GateEffect.Kind.SPD, 0.5, 10))


func test_a_growth_gate_turns_blue_the_moment_its_value_crosses_zero() -> void:
	var slot := GateSlot.new()
	add_child_autofree(slot)
	var span := Vector2(-2.0, 2.0)
	var panel := slot.get_child(0) as MeshInstance3D
	var material := panel.material_override as ShaderMaterial
	slot.show_gate(1, GateEffect.Kind.COUNT, -1.0, true, span, -10.0, 0.4)
	assert_eq(material.get_shader_parameter("tint"), GateSlot.NEGATIVE)
	assert_eq(slot.value_label.text, "−1")
	slot.show_gate(1, GateEffect.Kind.COUNT, 2.0, true, span, -10.0, 0.45)
	assert_eq(material.get_shader_parameter("tint"), GateSlot.POSITIVE, "blue in the same frame")
	assert_eq(slot.value_label.text, "+2")


func test_the_camera_keeps_the_squad_in_the_lowest_fifth_on_any_phone_shape() -> void:
	var camera := BattleCamera.new()
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 52.0
	add_child_autofree(camera)
	for screen: Vector2 in [Vector2(1080, 1920), Vector2(1080, 2400), Vector2(1440, 1920)]:
		var rest := camera.rest_for(screen)
		var tan_h := tan(deg_to_rad(camera.fov * 0.5))
		var tan_v := tan_h * screen.y / screen.x
		var front := rest.affine_inverse() * Vector3.ZERO
		var y := 0.5 - 0.5 * front.y / (-front.z * tan_v)
		assert_between(y, 0.8, 0.85, "front row height on %s" % screen)
		var wall := rest.affine_inverse() * Vector3(4.5, 0.0, 0.0)
		assert_lt(wall.x / (-wall.z * tan_h), 1.0, "the lane wall is on screen on %s" % screen)
		var far := rest.affine_inverse() * Vector3(0.0, 0.0, -40.0)
		assert_lt(0.5 - 0.5 * far.y / (-far.z * tan_v), 0.4, "far up the lane on %s" % screen)
		assert_eq(camera.pull_for(0.5, 4.5, screen), 0.0, "a small squad at a wall needs no pull")


func _renderers(app: BattleApp) -> Array[EntityRenderer]:
	var out: Array[EntityRenderer] = []
	for child in app.get_node("BattleView").get_children():
		if child is EntityRenderer:
			out.append(child as EntityRenderer)
	return out


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n
