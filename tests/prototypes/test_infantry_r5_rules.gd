extends GutTest
## Who is drawn and where, against the numbers of tools/art/r5/army_math.py (R5-2's pictures).

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const C2 := Rules.Mode.C2
const SPACING := 0.42


func test_drawn_counts() -> void:
	var real: Array[int] = [0, 1, 10, 30, 31, 45, 60, 100, 200, 300, 900]
	var drawn: Array[int] = [0, 1, 10, 30, 30, 37, 43, 61, 106, 150, 150]
	for k in real.size():
		assert_eq(Rules.drawn_count(real[k], C2), drawn[k], "%d soldiers" % real[k])
		assert_eq(Rules.drawn_count(real[k], Rules.Mode.C4), drawn[k], "C4 draws as many as C2")
		assert_eq(Rules.drawn_count(real[k], Rules.Mode.BASELINE), mini(real[k], 300))


func test_one_soldier_changes_the_drawn_count_by_one_at_most() -> void:
	for n in range(1, 301):
		var step := Rules.drawn_count(n, C2) - Rules.drawn_count(n - 1, C2)
		assert_between(step, 0, 1, "at %d" % n)
		assert_true(n <= Rules.drawn_count(n, C2) * 2, "two each are enough at %d" % n)


func test_small_squads_spread_out_until_a_hundred() -> void:
	assert_eq(Rules.small_spread(1, 1.3), 1.3)
	assert_eq(Rules.small_spread(30, 1.3), 1.3)
	assert_almost_eq(Rules.small_spread(45, 1.3), 1.2357, 0.0001)
	assert_eq(Rules.small_spread(100, 1.3), 1.0)
	assert_eq(Rules.small_spread(300, 1.1), 1.0)


func test_slots_are_the_games_round_formation() -> void:
	var game := Formation.hex_points(SPACING, SoldierStore.CAPACITY)
	var points := Rules.points()
	assert_eq(points.size(), SoldierStore.CAPACITY)
	for slot in points.size():
		assert_lt(points[slot].distance_to(game[slot] / SPACING), 0.0001, "slot %d" % slot)
		assert_eq(Rules.slot_at(points[slot].x, points[slot].y), slot)


func test_layout_matches_the_pictures() -> void:
	# soldiers: front, rear, half width of the drawn army in metres, from army_math.layout().
	var expected := {
		10: Vector3(0.0, 1.4185, 0.8190),
		30: Vector3(0.0, 2.8371, 1.3650),
		45: Vector3(0.2400, 3.2141, 1.7171),
		100: Vector3(0.2452, 3.9708, 2.1510),
		200: Vector3(0.0041, 5.9996, 2.8846),
		300: Vector3(0.0870, 7.2885, 3.5638),
	}
	for n: int in expected:
		var drawn := Rules.drawn_count(n, C2)
		var spread := Rules.small_spread(n, Rules.C2_SPREAD)
		var gap := Rules.figure_spacing(n, drawn, spread, SPACING)
		var shift := Rules.figure_shift(n, drawn, spread, SPACING)
		var numbers := Vector3(
			shift + Rules.front_z(drawn) * gap,
			shift + Rules.rear_z(drawn) * gap,
			Rules.half_width(drawn) * gap
		)
		assert_lt(numbers.distance_to(expected[n]), 0.001, "%d soldiers: %s" % [n, numbers])


func test_neighbours_are_one_spacing_away_and_mutual() -> void:
	var points := Rules.points()
	var near := Rules.neighbours()
	var bad := 0
	for slot in points.size():
		for k in Rules.NEIGHBOURS:
			var other := near[slot * Rules.NEIGHBOURS + k]
			if other < 0:
				continue
			var apart := points[slot].distance_to(points[other])
			var back := near.slice(other * Rules.NEIGHBOURS, (other + 1) * Rules.NEIGHBOURS)
			if absf(apart - 1.0) > 0.001 or not back.has(slot):
				bad += 1
	assert_eq(bad, 0)
