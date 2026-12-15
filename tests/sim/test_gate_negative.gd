extends GutTest
## Negative gates and their protection (GAME_DESIGN.md 5.4 rule 4, GAME_BALANCE.md 5.2): a negative
## gate always sits next to a raised, high-value gate, and a gate the squad cannot avoid is never
## negative, not even as the start of a growth ladder.

const ALL_GROWTH := {
	"gates.growth.chance": 1.0,
	"gates.growth.negative_start_chance": 1.0,
	"gates.budget.negative_chance": 1.0,
}


## Spawns one row and returns each gate's ladder, left to right, then clears the store.
func _make_row(w: SimWorld) -> Array:
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	var g := st.gates
	var by_x := {}
	for i in g.count:
		by_x[g.x_min[i]] = g.ladder.slice(g.ladder_start[i], g.ladder_start[i] + g.ladder_len[i])
	while g.count > 0:
		g.remove(g.count - 1)
	var xs := by_x.keys()
	xs.sort()
	var row := []
	for x: float in xs:
		row.append(by_x[x])
	return row


func test_the_raised_neighbour_of_a_negative_gate_never_becomes_a_growth_gate() -> void:
	# A growth ladder starts at 0.3 x budget, which would undo the 1.3 x raise that pays for
	# standing next to the negative gate.
	var w := SimTestKit.world(ALL_GROWTH, RunConfig.Mode.BATTLE, 5, 10)
	var checked := 0
	for r in 100:
		var row := _make_row(w)
		for k in row.size():
			if row[k][0] >= 0.0 or row[k].size() > 1:
				continue
			for j in [k - 1, k + 1]:
				if j >= 0 and j < row.size():
					assert_eq(row[j].size(), 1, "neighbour of a negative gate is a growth gate")
					checked += 1
	assert_gt(checked, 50)


func test_a_lone_gate_never_starts_its_growth_ladder_below_zero() -> void:
	# One soldier and every bonus capped leave one COUNT gate filling the lane. With no enemy in
	# range the squad cannot shoot it up, so a negative start would be an unavoidable loss.
	var w := SimTestKit.world(ALL_GROWTH, RunConfig.Mode.BATTLE, 7, 0)
	var st := SimTestKit.state(w)
	st.atk_bonus = 4.0
	st.spd_bonus = 2.0
	st.range_bonus = 0.5
	for r in 50:
		var row := _make_row(w)
		assert_eq(row.size(), 1)
		assert_gte(row[0][0], 0.0, "a gate with no alternative must not start negative")
