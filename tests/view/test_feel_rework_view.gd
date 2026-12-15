extends GutTest
## The view side of the P3 feel rework (D22): bullet looks by weapon tier, barrels, spike traps,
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
	assert_gt(length_3, length_0 * 3.0, "the laser is a long beam")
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
