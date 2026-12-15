extends GutTest
## Floating damage numbers (P3-6, GAME_DESIGN.md 10): hits on the same target a moment apart
## merge into one number, a cap bounds how many float at once, big hits stand out, and the
## settings switch turns them off. Fonts and motion are for the phone acceptance list.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")

var _numbers: DamageNumbers


func before_each() -> void:
	_numbers = DamageNumbers.new()
	add_child_autofree(_numbers)


func _shown() -> Array[Label3D]:
	var out: Array[Label3D] = []
	for child in _numbers.get_children():
		var label := child as Label3D
		if label.visible:
			out.append(label)
	return out


func test_hits_on_one_target_in_one_frame_show_one_summed_number() -> void:
	for k in 40:
		_numbers.add_hit(0.1, -10.0, 5.0)
	_numbers.flush(0.016)
	assert_eq(_shown().size(), 1)
	assert_eq(_shown()[0].text, "200")


func test_hits_a_moment_later_add_to_the_same_number() -> void:
	_numbers.add_hit(0.0, -10.0, 7.0)
	_numbers.flush(0.05)
	_numbers.add_hit(0.2, -10.3, 8.0)
	_numbers.flush(0.05)
	assert_eq(_shown().size(), 1)
	assert_eq(_shown()[0].text, "15")
	_numbers.flush(DamageNumbers.MERGE_SECONDS)
	_numbers.add_hit(0.0, -10.0, 3.0)
	_numbers.flush(0.01)
	assert_eq(_shown().size(), 2, "later hits start a new number")


func test_hits_far_apart_are_separate_numbers() -> void:
	_numbers.add_hit(-3.0, -10.0, 4.0)
	_numbers.add_hit(3.0, -10.0, 4.0)
	_numbers.add_hit(-3.0, -30.0, 4.0)
	_numbers.flush(0.016)
	assert_eq(_shown().size(), 3)


func test_a_volley_over_the_whole_field_respects_the_caps() -> void:
	for frame in 20:
		for k in 300:
			_numbers.add_hit(float(k % 16) - 8.0, -2.0 * float(k % 20) - 5.0, 3.0)
		_numbers.flush(0.016)
		assert_lte(_shown().size(), DamageNumbers.NEW_PER_FRAME * (frame + 1))
		assert_lte(_shown().size(), DamageNumbers.MAX_SHOWN)
	assert_eq(_shown().size(), DamageNumbers.MAX_SHOWN, "the pool fills but never grows")
	assert_eq(_numbers.get_child_count(), DamageNumbers.MAX_SHOWN)


func test_big_hits_are_gold_and_larger() -> void:
	for k in 5:
		_numbers.add_hit(-6.0 + 2.0 * k, -10.0, 10.0)
		_numbers.flush(0.016)
	_numbers.add_hit(6.0, -20.0, 200.0)
	_numbers.flush(0.016)
	var normal: Label3D = null
	var big: Label3D = null
	for label in _shown():
		if label.text == "200":
			big = label
		elif label.text == "10":
			normal = label
	assert_not_null(big)
	assert_not_null(normal)
	assert_eq(Color(big.modulate, 1.0), DamageNumbers.BIG_COLOR)
	assert_eq(Color(normal.modulate, 1.0), DamageNumbers.NORMAL_COLOR)
	assert_gt(big.pixel_size, normal.pixel_size)


func test_a_steady_stream_on_one_target_stays_white() -> void:
	# Merged hits pile up in one number; the pile is not a big hit.
	for k in 15:
		for j in 3:
			_numbers.add_hit(0.1, -10.0, 10.0)
		_numbers.flush(0.016)
	var shown := _shown()
	assert_eq(shown.size(), 1)
	assert_eq(shown[0].text, "450")
	assert_eq(Color(shown[0].modulate, 1.0), DamageNumbers.NORMAL_COLOR)


func test_a_heavy_single_hit_in_a_stream_turns_its_number_gold() -> void:
	# A long fight of steady hits must not raise the bar so far that a real heavy hit stays white.
	for k in 120:
		_numbers.add_hit(0.1, -10.0, 10.0)
		_numbers.flush(0.016)
	_numbers.add_hit(0.1, -10.0, 100.0)
	_numbers.flush(0.016)
	var gold := 0
	for label in _shown():
		if Color(label.modulate, 1.0) == DamageNumbers.BIG_COLOR:
			gold += 1
	assert_eq(gold, 1, "the number the heavy hit joined")


func test_clearing_forgets_what_a_typical_hit_was() -> void:
	for k in 30:
		_numbers.add_hit(0.1, -10.0, 1000.0)
		_numbers.flush(0.1)
	_numbers.clear()
	for k in 5:
		_numbers.add_hit(-6.0 + 2.0 * k, -10.0, 10.0)
		_numbers.flush(0.016)
	_numbers.add_hit(6.0, -20.0, 100.0)
	_numbers.flush(0.016)
	for label in _shown():
		if label.text == "100":
			assert_eq(Color(label.modulate, 1.0), DamageNumbers.BIG_COLOR)
			return
	fail_test("the 100 hit is not shown")


func test_numbers_fade_away() -> void:
	_numbers.add_hit(0.0, -10.0, 5.0)
	_numbers.flush(0.016)
	_numbers.flush(DamageNumbers.LIFE)
	assert_eq(_shown().size(), 0)


func test_numbers_are_digits_only() -> void:
	_numbers.add_hit(0.0, -10.0, 1234.4)
	_numbers.add_hit(3.0, -10.0, 0.2)
	_numbers.flush(0.016)
	for label in _shown():
		assert_true(label.text.is_valid_int(), "digits: %s" % label.text)


func test_switching_off_hides_and_ignores_numbers() -> void:
	_numbers.add_hit(0.0, -10.0, 5.0)
	_numbers.flush(0.016)
	_numbers.enabled = false
	assert_eq(_shown().size(), 0)
	_numbers.add_hit(0.0, -10.0, 5.0)
	_numbers.flush(0.016)
	assert_eq(_shown().size(), 0)


func test_the_battle_view_shows_hits_unless_switched_off() -> void:
	var app := BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(app)
	await wait_process_frames(3)
	var view := app.get_node("BattleView") as BattleView
	var numbers := app.get_node("BattleView/DamageNumbers") as DamageNumbers
	var events := SimEventBuffer.new()
	events.push(SimEventBuffer.Kind.ENEMY_HIT, 0.0, -20.0, 6.0, 0)
	events.push(SimEventBuffer.Kind.OBJECT_HIT, 3.0, -30.0, 9.0, -1)
	view.consume_events(events, 0.001)
	assert_eq(numbers.shown_count(), 2)
	view.set_damage_numbers(false)
	assert_eq(numbers.shown_count(), 0)
	view.consume_events(events, 0.001)
	assert_eq(numbers.shown_count(), 0)
