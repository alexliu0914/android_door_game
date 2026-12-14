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
	# 4 soldiers in one row, 0.5 m apart: the outer ones sit 0.75 m from the centre.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 3)
	w.step(SimTestKit.input(100.0))
	assert_almost_eq(w.squad_x, 4.5 - 0.75 - 0.2, 0.0001)
	var widest := -INF
	for x in w.soldier_x:
		widest = maxf(widest, x)
	assert_almost_eq(widest, 4.5 - 0.2, 0.0001)
	w.step(SimTestKit.input(-100.0))
	assert_almost_eq(w.squad_x, -(4.5 - 0.75 - 0.2), 0.0001)


func test_formation_fills_rows_front_to_back() -> void:
	var w := SimTestKit.world({"battle.squad.formation_columns": 3}, RunConfig.Mode.BATTLE, 1, 4)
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
