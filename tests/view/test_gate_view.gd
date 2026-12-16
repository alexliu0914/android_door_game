extends GutTest
## Gates on screen (P2-1) and what a passed gate says. Colours and layout are for the phone
## acceptance list; here: the right text, the right pool, and no nodes created in play.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")

var _app: BattleApp


func before_each() -> void:
	_app = BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(_app)
	await wait_process_frames(3)


func test_value_text_for_every_effect_and_sign() -> void:
	assert_eq(GateText.value_text(GateEffect.Kind.COUNT, 12.0), "+12")
	assert_eq(GateText.value_text(GateEffect.Kind.COUNT, -8.0), "−8")
	assert_eq(GateText.value_text(GateEffect.Kind.COUNT, 0.0), "+0")
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 1.5), "×1.5")
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 2.0), "×2")
	assert_eq(GateText.value_text(GateEffect.Kind.ATK, 0.2), "+20%")
	assert_eq(GateText.value_text(GateEffect.Kind.SPD, 0.15), "+15%")
	assert_eq(GateText.value_text(GateEffect.Kind.RANGE, 0.2), "+20%")
	assert_eq(GateText.value_text(GateEffect.Kind.ATK, 0.125), "+12.5%")
	assert_eq(GateText.value_text(GateEffect.Kind.UNIT, 4.0), "+4")
	assert_eq(GateText.value_text(GateEffect.Kind.DIVIDE, -1.0), "÷2")
	assert_eq(GateText.value_text(GateEffect.Kind.DIVIDE, -2.0), "÷3")
	assert_eq(GateText.value_text(GateEffect.Kind.DIVIDE, 0.0), "+0", "a divide shot up adds")
	assert_eq(GateText.value_text(GateEffect.Kind.DIVIDE, 3.0), "+3")


func test_a_multiplier_shows_every_decimal_of_its_rounding_step() -> void:
	# BACKLOG (PR #2): with multiply.round 0.05 a x1.25 gate used to read x1.3.
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 1.25), "×1.25")
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 1.05), "×1.05")
	# float32 storage of x1.3 is 1.2999999523.
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 1.2999999523), "×1.3")
	assert_eq(GateText.value_text(GateEffect.Kind.MULTIPLY, 2.0), "×2")


func test_caption_names_bonuses_and_marks_growth_gates_by_how_to_grow_them() -> void:
	# D20: a growth gate has up to 100 levels, so the caption tells the player to shoot it and the
	# big number and the bar show where it stands.
	assert_eq(GateText.caption_text(GateEffect.Kind.COUNT, false), "")
	assert_eq(GateText.caption_text(GateEffect.Kind.ATK, false), "ATK")
	assert_eq(GateText.caption_text(GateEffect.Kind.COUNT, true), "SHOOT UP")
	assert_eq(GateText.caption_text(GateEffect.Kind.SPD, true), "SPD SHOOT UP")


func test_gate_text_uses_no_cjk_glyphs() -> void:
	# Gate labels are Label3D, which needs a font holding every glyph. The bundled default font has
	# no CJK, and a machine without a CJK system font (CI) logs "Parameter fd is null" for each one.
	var texts: PackedStringArray = []
	for kind in GateEffect.KIND_COUNT:
		for growth in [false, true]:
			texts.append(GateText.caption_text(kind, growth))
		for value in [-8.0, 0.0, 1.5, 0.2]:
			texts.append(GateText.value_text(kind, value))
	for text in texts:
		for k in text.length():
			assert_lt(text.unicode_at(k), 0x2E80, "CJK character in gate text %s" % text)


func test_only_a_cost_is_red() -> void:
	assert_false(GateText.is_positive(GateEffect.Kind.COUNT, -5.0))
	assert_false(GateText.is_positive(GateEffect.Kind.DIVIDE, -1.0))
	assert_true(GateText.is_positive(GateEffect.Kind.DIVIDE, 0.0))
	assert_true(GateText.is_positive(GateEffect.Kind.COUNT, 0.0), "a ladder at +0 no longer costs")
	assert_true(GateText.is_positive(GateEffect.Kind.COUNT, 7.0))
	assert_true(GateText.is_positive(GateEffect.Kind.MULTIPLY, 1.3))
	assert_true(GateText.is_positive(GateEffect.Kind.ATK, 0.2))


func test_vibration_is_longer_and_stronger_for_a_multiplier() -> void:
	var plain := Haptics.gate_pattern(GateEffect.Kind.COUNT, 10.0)
	var multiply := Haptics.gate_pattern(GateEffect.Kind.MULTIPLY, 1.5)
	var cost := Haptics.gate_pattern(GateEffect.Kind.COUNT, -5.0)
	assert_gt(multiply.x, plain.x)
	assert_gt(multiply.y, plain.y)
	assert_ne(cost, plain, "a cost feels different from a gain")
	assert_between(plain.x, 1.0, 100.0, "short")
	Haptics.vibrate(plain)  # must not crash where there is no vibrator


func test_debug_button_spawns_a_gate_row() -> void:
	assert_eq(_app.world().gate_count, 0)
	_app.get_node("DebugMenu").gate_row_requested.emit()
	await wait_process_frames(3)
	var w := _app.world()
	assert_gte(w.gate_count, 2)
	assert_lte(w.gate_count, 3)


func test_every_gate_is_drawn_with_its_text() -> void:
	_app.get_node("DebugMenu").gate_row_requested.emit()
	await wait_process_frames(3)
	var w := _app.world()
	var slots := _slots()
	assert_eq(slots.size(), GateStore.CAPACITY)
	var shown := 0
	for i in slots.size():
		assert_eq(slots[i].visible, i < w.gate_count, "slot %d visibility" % i)
		if i >= w.gate_count:
			continue
		shown += 1
		var kind := w.gate_effect[i]
		var growth := w.gate_is_growth[i]
		var value := GateText.value_text(kind, w.gate_value[i])
		var extra := ""
		if kind == GateEffect.Kind.MULTIPLY and not growth:
			var capped := w.soldier_total > SoldierStore.CAPACITY
			var texts := GateText.multiply_texts(w.gate_value[i], w.gate_gain[i], capped)
			value = texts[0]
			extra = texts[1]
		assert_eq(slots[i].value_label.text, value)
		var unit := w.gate_unit[i]
		var unit_label := w.unit_label(unit) if unit >= 0 else ""
		var sealed := w.gate_seal_hp[i] > 0.0
		var top := w.gate_max_gain[i] if growth else NAN
		var caption := GateText.caption_text(kind, growth, unit_label, sealed, top, extra)
		assert_eq(slots[i].caption_label.text, caption)
		assert_eq(slots[i].caption_label.visible, not caption.is_empty())
		var centre := (w.gate_x_min[i] + w.gate_x_max[i]) * 0.5
		assert_almost_eq(slots[i].position.x, centre, 0.001)
	assert_eq(shown, w.gate_count)


func test_gates_scroll_and_nothing_is_created_while_they_come_and_go() -> void:
	var nodes_before := _count_nodes(_app)
	_app.get_node("DebugMenu").invincible_toggled.emit(true)
	_app.get_node("DebugMenu").gate_row_requested.emit()
	_app.get_node("DebugMenu").spawn_requested.emit(30)
	_app.game_speed = 8.0
	await wait_until(func() -> bool: return _app.world().gate_count > 0, 5.0)
	var first_z := _slots()[0].position.z
	await wait_process_frames(5)
	assert_gt(_slots()[0].position.z, first_z, "a gate moves towards the squad")
	# Rows keep arriving; wait until one reaches the squad and its gates disappear.
	var peak := [0]
	var passed := func() -> bool:
		peak[0] = maxi(peak[0], _app.world().gate_count)
		return _app.world().gate_count < peak[0]
	await wait_until(passed, 30.0)
	assert_lt(_app.world().gate_count, peak[0], "a row was passed")
	assert_false(_slots()[_app.world().gate_count].visible)
	assert_eq(_count_nodes(_app), nodes_before, "gates, shots and hits must not add nodes")


func test_drawing_does_not_change_the_simulation() -> void:
	_app.get_node("DebugMenu").gate_row_requested.emit()
	_app.get_node("DebugMenu").spawn_requested.emit(20)
	await wait_process_frames(3)
	var view := _app.get_node("BattleView") as BattleView
	var before := _app.world().state_hash()
	view.render(0.5)
	view.consume_events(SimEventBuffer.new(), 0.016)
	assert_eq(_app.world().state_hash(), before)


func _slots() -> Array[GateSlot]:
	var out: Array[GateSlot] = []
	for child in _app.get_node("BattleView/Gates").get_children():
		out.append(child as GateSlot)
	return out


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n


func test_a_slot_that_shows_another_gate_does_not_keep_the_old_pop() -> void:
	# Slots follow store indices, and a passed row's slots are taken by the next row's gates.
	var slot := GateSlot.new()
	add_child_autofree(slot)
	var span := Vector2(-4.5, 0.0)
	slot.show_gate(1, GateEffect.Kind.COUNT, 5.0, true, span, -3.0, 0.5)
	slot.pop()
	slot.tick(0.0)
	assert_gt(slot.scale.x, 1.0, "the grown gate pops")
	slot.show_gate(2, GateEffect.Kind.COUNT, 3.0, false, span, -40.0, 1.0)
	slot.tick(0.0)
	assert_eq(slot.scale, Vector3.ONE, "the next row's gate starts without the pop")


func test_a_growth_gate_shows_its_max_gain_and_turns_gold_only_past_the_safe_gate() -> void:
	# P4-A1.5: the label promises what the gate gives full, and gold means "already beats the
	# row's safe gate", nothing else.
	var slot := GateSlot.new()
	add_child_autofree(slot)
	var span := Vector2(-2.0, 2.0)
	var material := (slot.get_child(0) as MeshInstance3D).material_override as ShaderMaterial
	slot.max_gain = 40.0
	slot.gain = -10.0
	slot.show_gate(1, GateEffect.Kind.COUNT, -10.0, true, span, -10.0, 0.1)
	assert_eq(slot.caption_label.text, "MAX +40")
	assert_ne(material.get_shader_parameter("edge_color"), GateSlot.GROWTH_EDGE, "not gold yet")
	slot.gain = 25.0
	slot.beats_safe = true
	slot.show_gate(1, GateEffect.Kind.COUNT, 25.0, true, span, -10.0, 0.7)
	assert_eq(material.get_shader_parameter("edge_color"), GateSlot.GROWTH_EDGE)
	assert_eq(slot.value_label.text, "+25", "the big number stays the live value")


func test_a_growth_gate_flashes_once_when_it_fills() -> void:
	var slot := GateSlot.new()
	add_child_autofree(slot)
	var span := Vector2(-2.0, 2.0)
	slot.max_gain = 40.0
	slot.show_gate(1, GateEffect.Kind.COUNT, 30.0, true, span, -10.0, 0.9)
	slot.tick(1.0)
	assert_eq(slot.scale, Vector3.ONE)
	slot.show_gate(1, GateEffect.Kind.COUNT, 40.0, true, span, -9.0, 1.0)
	slot.tick(0.01)
	assert_gt(slot.scale.x, 1.0, "bumps when full")
	slot.tick(1.0)
	slot.show_gate(1, GateEffect.Kind.COUNT, 40.0, true, span, -8.0, 1.0)
	slot.tick(0.01)
	assert_eq(slot.scale, Vector3.ONE, "only once")


func test_a_multiplier_shows_the_soldiers_it_adds() -> void:
	# Below the field it counts: the factor, with the soldiers as caption. Past it: the soldiers.
	assert_eq(GateText.multiply_texts(1.2, 12.0, false), PackedStringArray(["×1.2", "+12"]))
	assert_eq(GateText.multiply_texts(1.2, 60.0, true), PackedStringArray(["+60", "×1.2"]))
	assert_eq(GateText.caption_text(GateEffect.Kind.COUNT, true, "", false, 80.0), "MAX +80")
