extends GutTest
## Damage a growth gate needs per level (D23, GAME_BALANCE.md section 11): the whole army's fire
## fills any growth gate in about growth.fill_seconds (2 s in the test data), whatever its size or
## number of levels. Test rifles deal 20 DPS; scale.floor is 6.

const GROWTH := [{"weight": 1, "gates": [{"effect": "count", "start": -1.5, "top": 2.5}]}]


## The lone growth gate's levels and level_hp for an army of `soldiers`.
func _gate(soldiers: int, templates: Array = GROWTH) -> Vector2:
	var w := SimTestKit.world(
		{"gates.templates": templates}, RunConfig.Mode.BATTLE, 1, soldiers - 1
	)
	var st := SimTestKit.state(w)
	GateRowSim.spawn_row(st)
	return Vector2(st.gates.levels[0], st.gates.level_hp[0])


func test_filling_a_gate_takes_fill_seconds_of_the_armys_fire() -> void:
	# 20 soldiers: 400 power; a lone gate starts at 0 (it cannot be dodged) and tops at +50.
	var gate := _gate(20)
	assert_eq(gate.x, 51.0)
	assert_almost_eq((gate.x - 1.0) * gate.y, 2.0 * 400.0, 1e-3)


func test_army_size_does_not_change_the_fill_time() -> void:
	for soldiers in [10, 40, 150]:
		var gate := _gate(soldiers)
		var power: float = soldiers * 20.0
		assert_almost_eq((gate.x - 1.0) * gate.y / power, 2.0, 1e-3, "%d soldiers" % soldiers)


func test_a_small_army_pays_as_scale_floor_soldiers() -> void:
	# One soldier counts as 6: 120 power, 2 s of it.
	var gate := _gate(1)
	assert_almost_eq((gate.x - 1.0) * gate.y, 240.0, 1e-3)


func test_a_plain_gate_has_no_level_hp() -> void:
	var gate := _gate(10, [{"weight": 1, "gates": [{"effect": "count", "start": 1.0}]}])
	assert_eq(gate.x, 1.0)
	assert_eq(gate.y, 0.0)
