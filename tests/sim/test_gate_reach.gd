extends GutTest
## Row size against army size (ARCHITECTURE.md 4.9): a row never holds more gates than the
## squad can choose between. A wide formation cannot out-overlap the middle of three gates.

const NO_GROWTH := {"gates.growth.chance": 0.0}


## Spawns one row and returns its gates (effect, ladder), then clears the store.
func _make_row(w: SimWorld) -> Array:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var g := st.gates
	var gates := []
	for i in g.count:
		gates.append({"effect": g.effect[i], "x0": g.x_min[i]})
	while g.count > 0:
		g.remove(g.count - 1)
	return gates


func test_a_big_army_gets_rows_of_two_so_every_gate_stays_reachable() -> void:
	# 300 soldiers are 15 columns, 3.7 m half-width: in a row of three the outer gates can never
	# out-overlap the middle one, so the generator must not make three-gate rows.
	var overrides := NO_GROWTH.duplicate()
	overrides["gates.rows.min_gates"] = 3
	var w := SimTestKit.world(overrides, RunConfig.Mode.BATTLE, 11, 299)
	for r in 50:
		assert_eq(_make_row(w).size(), 2)


func test_a_small_army_still_gets_rows_of_three() -> void:
	var overrides := NO_GROWTH.duplicate()
	overrides["gates.rows.min_gates"] = 3
	var w := SimTestKit.world(overrides, RunConfig.Mode.BATTLE, 11, 4)
	assert_eq(_make_row(w).size(), 3)


func test_every_gate_of_a_generated_row_can_be_taken() -> void:
	# For army sizes on both sides of the limit, pushing the squad fully left, centre and right
	# must pick the left, middle and right gate of any row the generator makes.
	var overrides := NO_GROWTH.duplicate()
	overrides["gates.budget.negative_chance"] = 0.0
	for extra in [4, 15, 30, 37, 45, 80, 299]:
		var w := SimTestKit.world(overrides, RunConfig.Mode.BATTLE, 3, extra)
		var st := SimTestKit.state(w)
		GateRowSim.spawn_row(st)
		var n := st.gates.count
		var limit := st.half_lane() - st.formation_extent
		var targets := [-limit, 0.0, limit] if n == 3 else [-limit, limit]
		var picked := []
		for x: float in targets:
			picked.append(_picked_slot(st, x))
		assert_eq(picked, range(n), "army %d, %d gates" % [extra + 1, n])


## Which gate (0 = leftmost) the squad would take at squad_x, by GateSim's own overlap rule.
func _picked_slot(st: SimState, squad_x: float) -> int:
	var g := st.gates
	var lefts := []
	for i in g.count:
		lefts.append(g.x_min[i])
	lefts.sort()
	var keep := st.squad_x
	st.squad_x = squad_x
	var i := GateSim.pick(st, g.row[0])
	st.squad_x = keep
	return lefts.find(g.x_min[i])
