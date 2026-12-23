extends GutTest
## How many figures stand for how many soldiers, how far apart, and which types they are (P4-A6.1).

var _rules: ArmyRules


func before_all() -> void:
	_rules = ArmyRules.new(DataRegistry.load_dir())


func test_drawn_counts() -> void:
	var table := {
		0: 0,
		1: 1,
		5: 5,
		10: 10,
		20: 20,
		30: 30,
		50: 39,
		75: 50,
		100: 61,
		150: 83,
		200: 106,
		250: 128,
		300: 150
	}
	for real: int in table:
		assert_eq(ArmyGrid.drawn_count(real), table[real], "%d soldiers" % real)
	for real in range(1, 301):
		var step := ArmyGrid.drawn_count(real) - ArmyGrid.drawn_count(real - 1)
		assert_between(step, 0, 1, "one more soldier is never more than one more figure")
		assert_lte(real, ArmyGrid.drawn_count(real) * ArmyGrid.MAX_LOAD)


func test_spacing_follows_the_rule() -> void:
	for real in range(1, 301):
		var spread: float = (
			1.10 if real <= 30 else lerpf(1.10, 1.0, clampf((real - 30) / 70.0, 0.0, 1.0))
		)
		var want: float = 0.42 * sqrt(float(real) / ArmyGrid.drawn_count(real)) * spread
		assert_almost_eq(_rules.grid.gap(real), want, 1e-5, "%d soldiers" % real)
	assert_true(is_finite(_rules.grid.gap(0)), "an empty field divides by nothing")
	assert_eq(_rules.grid.depth(0), 0.0)


func test_figures_cover_the_ground_of_the_real_army() -> void:
	for real in range(31, 301):
		var drawn := ArmyGrid.drawn_count(real)
		var wide: float = _rules.grid.half_width(drawn) * _rules.grid.gap(real)
		var real_wide := _rules.grid.half_width(real) * _rules.grid.spacing
		assert_almost_eq(wide, real_wide * ArmyGrid.spread(real), 0.45, "%d soldiers" % real)


func test_every_share_of_two_types() -> void:
	for total in [1, 2, 3, 29, 30, 31, 32, 60, 99, 100, 101, 173, 299, 300]:
		var due := ArmyGrid.drawn_count(total)
		var drawn := PackedInt32Array([0, 0])
		for some in total + 1:
			var counts := PackedInt32Array([total - some, some])
			drawn = ArmyRules.apportion(counts, due, drawn)
			assert_eq(drawn[0] + drawn[1], due)
			for type in 2:
				assert_eq(drawn[type] > 0, counts[type] > 0, "%s of %s" % [drawn, counts])
				assert_lte(counts[type], drawn[type] * ArmyGrid.MAX_LOAD)
				assert_lte(drawn[type], counts[type], "never more figures than soldiers")
				if drawn[type] > 1:
					var share: float = float(due) * counts[type] / total
					assert_almost_eq(float(drawn[type]), share, 1.0)


func test_a_tie_keeps_what_is_drawn() -> void:
	# 150 figures for 299 + 1 ... shares of 74.5 and 75.5: either way is right, so nothing changes.
	var counts := PackedInt32Array([149, 151])
	for drawn: Array in [[74, 76], [75, 75]]:
		var kept := ArmyRules.apportion(counts, 150, PackedInt32Array(drawn))
		assert_eq(Array(kept), drawn)


func test_three_types_each_get_somebody() -> void:
	var out := ArmyRules.apportion(PackedInt32Array([298, 1, 1]), 150, PackedInt32Array())
	assert_eq(Array(out), [148, 1, 1])


func test_the_front_rows_go_to_the_shotguns() -> void:
	var types := _rules.bands(150, PackedInt32Array([130, 20]))
	var rear := -INF
	var front := INF
	for slot in 150:
		var z := _rules.grid.points[slot].y
		if types[slot] == 1:
			rear = maxf(rear, z)
		else:
			front = minf(front, z)
	assert_eq(types.count(1), 20)
	assert_lte(rear, front)


func test_slots_and_soldiers_share_the_games_grid() -> void:
	var grid := _rules.grid
	for slot in ArmyGrid.CAPACITY:
		assert_eq(grid.slot_at(grid.points[slot].x, grid.points[slot].y), slot)
