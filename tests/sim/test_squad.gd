extends GutTest
## SquadSim: lateral input moves the squad; the widest row stays inside the lane.


func test_lateral_input_moves_the_squad() -> void:
	var w := SimTestKit.world()
	w.step(SimTestKit.input(1.25))
	assert_almost_eq(w.squad_x, 1.25, 0.0001)
	assert_almost_eq(w.soldier_x[0], 1.25, 0.0001)
	w.step(SimTestKit.input(-0.5))
	assert_almost_eq(w.squad_x, 0.75, 0.0001)


func test_squad_stays_inside_the_lane() -> void:
	# 4 soldiers: a row of 3, 0.5 m apart, and one behind. The outer ones sit 0.5 m from the
	# centre.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 3)
	w.step(SimTestKit.input(100.0))
	assert_almost_eq(w.squad_x, 4.5 - 0.5 - 0.2, 0.0001)
	var widest := -INF
	for x in w.soldier_x:
		widest = maxf(widest, x)
	assert_almost_eq(widest, 4.5 - 0.2, 0.0001)
	w.step(SimTestKit.input(-100.0))
	assert_almost_eq(w.squad_x, -(4.5 - 0.5 - 0.2), 0.0001)


func test_formation_fills_rows_front_to_back() -> void:
	# A width ratio of 0.12 allows (0.12 * 9 m) / 0.5 m = 2 steps, so 3 columns.
	var w := SimTestKit.world(
		{"battle.squad.formation_max_width_ratio": 0.12}, RunConfig.Mode.BATTLE, 1, 4
	)
	assert_eq(w.soldier_count, 5)
	var rows := {}
	for z in w.soldier_z:
		rows[z] = rows.get(z, 0) + 1
	assert_eq(rows, {0.0: 3, 0.5: 2})


func test_previous_positions_trail_by_one_step() -> void:
	var w := SimTestKit.world()
	w.step(SimTestKit.input(1.0))
	w.step(SimTestKit.input(0.5))
	assert_almost_eq(w.soldier_prev_x[0], 1.0, 0.0001)
	assert_almost_eq(w.soldier_x[0], 1.5, 0.0001)
