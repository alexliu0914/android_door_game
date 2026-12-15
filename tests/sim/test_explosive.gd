extends GutTest
## Explosive barrels (P3-17, D22, ARCHITECTURE.md 4.11): breaking one blasts every barrel and
## enemy within explosion.radius (2 m in the test data) for damage_ratio (3) x a barrel's base hit
## points (10 x hp_scale), so explosive barrels set off their neighbours in a chain.


func _world() -> SimWorld:
	return SimTestKit.world({"enemies.enemies.0.speed": 0.0})


func _barrel(w: SimWorld, x: float, z: float, hp: float, explosive: bool = false) -> int:
	var c := SimTestKit.state(w).crates
	var i := c.add(x, 0.5, z, hp, CrateReward.Kind.NONE, 0.0)
	c.explosive[i] = 1 if explosive else 0
	return i


func test_an_explosive_barrel_blasts_what_stands_near_it() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	_barrel(w, 0.0, -10.0, 1.0, true)
	_barrel(w, 1.5, -10.0, 1000.0)
	_barrel(w, 3.5, -10.0, 1000.0)
	st.enemies.add(0, -1.0, -11.0, 100.0)
	CrateSim.damage(st, 0, 5.0, 0.0, -10.0)
	assert_almost_eq(st.crates.hp[1], 970.0, 1e-3, "1.5 m away: 3 x 10")
	assert_eq(st.crates.hp[2], 1000.0, "3.5 m away: out of reach")
	assert_almost_eq(st.enemies.hp[0], 70.0, 1e-3)
	var ev := SimTestKit.drain(w)
	assert_eq(ev.count_of(SimEventBuffer.Kind.EXPLOSION), 1)


func test_explosions_chain() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	_barrel(w, 0.0, -10.0, 1.0, true)
	_barrel(w, 1.5, -10.0, 20.0, true)
	_barrel(w, 3.0, -10.0, 1000.0)
	CrateSim.damage(st, 0, 5.0, 0.0, -10.0)
	assert_eq(st.crates.hp[1], 0.0, "the neighbour blew too")
	assert_almost_eq(st.crates.hp[2], 970.0, 1e-3, "reached only by the second blast")
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.EXPLOSION), 2)


func test_a_plain_barrel_does_not_explode() -> void:
	var w := _world()
	var st := SimTestKit.state(w)
	_barrel(w, 0.0, -10.0, 1.0)
	_barrel(w, 1.0, -10.0, 1000.0)
	CrateSim.damage(st, 0, 5.0, 0.0, -10.0)
	assert_eq(st.crates.hp[1], 1000.0)
	assert_eq(SimTestKit.drain(w).count_of(SimEventBuffer.Kind.EXPLOSION), 0)


func test_the_generator_makes_explosive_barrels_without_rewards() -> void:
	var w := (
		SimTestKit
		. world(
			{
				"levels.levels.0.barrel_rows.count": 1,
				"obstacles.barrels.explosive_chance": 1.0,
				"obstacles.barrels.reward_chance": 1.0,
			}
		)
	)
	w.step(SimTestKit.input())
	var st := SimTestKit.state(w)
	assert_eq(st.crates.count, 3)
	for i in st.crates.count:
		assert_eq(st.crates.explosive[i], 1)
		assert_eq(st.crates.reward[i], CrateReward.Kind.NONE, "a bomb is not a gift")
	assert_eq(w.crates.explosive, PackedInt32Array([1, 1, 1]))
