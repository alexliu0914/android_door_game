extends GutTest
## Same seed and same inputs give the same state_hash(); a different seed gives a different run.


func _scripted(w: SimWorld, steps: int) -> void:
	var input := SimInput.new()
	for k in steps:
		input.lateral = 0.05 if (k / 90) % 2 == 0 else -0.05
		input.spawn_enemies = 2 if k % 45 == 0 else 0
		w.step(input)


func _world(run_seed: int) -> SimWorld:
	return SimTestKit.world(
		{"levels.levels.0.waves.spread": 3.0}, RunConfig.Mode.BATTLE, run_seed, 15
	)


func test_same_seed_and_input_give_same_hash() -> void:
	var a := _world(7)
	var b := _world(7)
	_scripted(a, 900)
	_scripted(b, 900)
	assert_gt(a.kills, 0, "the scenario must exercise combat")
	assert_eq(a.state_hash(), b.state_hash())


func test_different_seed_gives_different_hash() -> void:
	var a := _world(7)
	var b := _world(8)
	_scripted(a, 300)
	_scripted(b, 300)
	assert_ne(a.state_hash(), b.state_hash())


func test_hash_changes_as_the_world_advances() -> void:
	var w := _world(7)
	var first := w.state_hash()
	_scripted(w, 1)
	assert_ne(w.state_hash(), first)


func test_rng_streams_are_independent() -> void:
	var a := SimRng.new(5)
	var b := SimRng.new(5)
	for i in 10:
		a.next_float(SimRng.Stream.GATE)
	assert_eq(a.next_float(SimRng.Stream.SPAWN), b.next_float(SimRng.Stream.SPAWN))
	assert_ne(a.next_float(SimRng.Stream.GATE), b.next_float(SimRng.Stream.GATE))


func test_rng_streams_differ_from_each_other() -> void:
	var r := SimRng.new(5)
	assert_ne(r.next_float(SimRng.Stream.SPAWN), r.next_float(SimRng.Stream.ENEMY))
