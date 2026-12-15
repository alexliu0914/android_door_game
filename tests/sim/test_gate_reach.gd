extends GutTest
## Row size against army size (ARCHITECTURE.md 4.9, 4.11): a row never holds more gates than the
## squad can choose between. A wide formation cannot out-overlap the middle of three gates.

const THREE := [
	{
		"weight": 1,
		"gates":
		[
			{"effect": "count", "start": 1.0},
			{"effect": "count", "start": 2.0},
			{"effect": "count", "start": 3.0},
		],
	}
]


func _world(soldiers: int, seed_value: int = 11) -> SimWorld:
	return SimTestKit.world(
		{"gates.templates": THREE}, RunConfig.Mode.BATTLE, seed_value, soldiers - 1
	)


func _row_size(w: SimWorld) -> int:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var n := st.gates.count
	while st.gates.count > 0:
		st.gates.remove(st.gates.count - 1)
	return n


func test_a_big_army_gets_rows_of_two_so_every_gate_stays_reachable() -> void:
	var w := _world(300)
	for r in 20:
		assert_eq(_row_size(w), 2)


func test_a_small_army_still_gets_rows_of_three() -> void:
	assert_eq(_row_size(_world(5)), 3)


func test_every_gate_of_a_generated_row_can_be_taken() -> void:
	# Pushing the squad fully left, centre and right picks the left, middle and right gate.
	for soldiers in [5, 16, 31, 38, 46, 81, 300]:
		var st := SimTestKit.state(_world(soldiers, 3))
		GateRowSim.spawn_row(st)
		var n := st.gates.count
		var limit := st.half_lane() - st.formation_extent
		var targets := [-limit, 0.0, limit] if n == 3 else [-limit, limit]
		var picked := []
		for x: float in targets:
			picked.append(_picked_slot(st, x))
		assert_eq(picked, range(n), "army %d, %d gates" % [soldiers, n])


## Which gate (0 = leftmost) the squad would take at squad_x, by GateSim's own rule.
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


func test_a_row_that_became_too_narrow_for_the_army_still_lets_it_choose() -> void:
	# A row of three 3 m gates met by an army of 300 (3.7 m half-width): by overlap the middle
	# gate would win everywhere; the fallback picks by where the squad stands within its reach.
	var w := SimTestKit.world({}, RunConfig.Mode.BATTLE, 1, 299)
	var st := SimTestKit.state(w)
	for k in 3:
		SimTestKit.put_gate(
			w, GateEffect.Kind.COUNT, k + 1.0, 0.0, Vector2(-4.5 + 3 * k, -1.5 + 3 * k)
		)
	var limit := st.half_lane() - st.formation_extent
	assert_gt(st.formation_extent, 3.0, "wider than one gate")
	var picked := []
	for x: float in [-limit, 0.0, limit]:
		st.squad_x = x
		picked.append(st.gates.value(GateSim.pick(st, 0)))
	assert_eq(picked, [1.0, 2.0, 3.0], "left, middle and right are all reachable")
