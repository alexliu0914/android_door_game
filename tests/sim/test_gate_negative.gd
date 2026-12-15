extends GutTest
## A gate the squad cannot avoid is never a loss (GAME_DESIGN.md 5.4): when a row holds a single
## gate, by its template or because a big army only fits one, its growth ladder starts at zero
## or above, and a row cut short for a big army drops negative plain gates first.


func _row(templates: Array, soldiers: int) -> Array:
	var w := SimTestKit.world(
		{"gates.templates": templates}, RunConfig.Mode.BATTLE, 7, soldiers - 1
	)
	var st := SimTestKit.state(w)
	var rows := []
	for r in 20:
		GateRowSim.spawn_row(st)
		var row := []
		for i in st.gates.count:
			row.append(SimTestKit.ladder_of(st.gates, i))
		rows.append(row)
		while st.gates.count > 0:
			st.gates.remove(st.gates.count - 1)
	return rows


func test_a_lone_gate_never_starts_its_growth_ladder_below_zero() -> void:
	var lone := [{"weight": 1, "gates": [{"effect": "count", "start": -1.5, "top": 2.5}]}]
	for row: Array in _row(lone, 10):
		assert_eq(row.size(), 1)
		assert_gte(row[0][0], 0.0, "a gate with no alternative must not start negative")


func test_a_row_cut_for_a_big_army_keeps_its_gain_not_its_loss() -> void:
	# 300 soldiers fit two gates; of a negative plain gate and two gains, the loss is dropped.
	var three := [
		{
			"weight": 1,
			"gates":
			[
				{"effect": "count", "start": -0.5},
				{"effect": "count", "start": 0.2},
				{"effect": "count", "start": 0.3},
			],
		}
	]
	for row: Array in _row(three, 300):
		assert_eq(row.size(), 2)
		for ladder: PackedFloat32Array in row:
			assert_gt(ladder[0], 0.0)
