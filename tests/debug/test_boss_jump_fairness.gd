extends GutTest
## The jump on the real data is fair (P4-A, D25, Codex's review): with the lane 9 m wide and the
## army up to 7.6 m, "did the squad centre leave the circle" is not the test; what counts is how
## many soldiers fall. A small army that moves in time loses nobody, from the middle or from either
## wall; a full army cannot always leave the circle, but moving to the best place it can reach
## (the greedy bot's circle dodge) loses clearly fewer than standing still. Standing still is not
## pinned to the cap everywhere, so the dodge is not hidden behind it.

const SIDES: Array[float] = [-1.0, 0.0, 1.0]


## Soldiers the first (forced) jump knocks out, and the field it landed on. The squad first walks
## to `side` (-1 left wall, 0 middle, 1 right wall), then either stands or dodges.
func _jump(soldiers: int, side: float, dodge: bool, phase: int = 0) -> Vector2i:
	var reg := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(9), reg)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, 0, soldiers - 1)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	input.skip_to_boss = false
	input.boss_attack = BossAttack.Force.JUMP
	st.boss_max_hp = 1e12
	st.boss_hp = 1e12
	st.boss_phase = phase
	var bot := GreedyBot.new(reg)
	var step := Bot.MAX_SPEED * SimWorld.DT
	for k in 1200:
		var target := w.squad_x
		if w.boss.state == BossSim.State.ENTER or w.boss.state == BossSim.State.REST:
			target = side * w.lane_width
		elif dodge and w.boss.state == BossSim.State.TELEGRAPH:
			target = bot.dodge_x(w)
		input.lateral = clampf(target - w.squad_x, -step, step)
		var field := w.soldier_count
		w.step(input)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			if ev.kind[i] == SimEventBuffer.Kind.BOSS_JUMP_LANDED:
				return Vector2i(int(ev.value[i]), field)
	return Vector2i(-1, 0)


func test_a_small_army_that_moves_loses_nobody_from_anywhere() -> void:
	for soldiers in [5, 60]:
		for side in SIDES:
			var still := _jump(soldiers, side, false)
			var moved := _jump(soldiers, side, true)
			assert_gt(still.x, 0, "%d soldiers at %d: standing still is hit" % [soldiers, side])
			assert_eq(moved.x, 0, "%d soldiers at %d: dodged completely" % [soldiers, side])


func test_a_full_army_loses_clearly_fewer_by_moving() -> void:
	for side in SIDES:
		var still := _jump(300, side, false)
		var moved := _jump(300, side, true)
		assert_gt(still.x, 0)
		assert_lt(moved.x, still.x * 0.7, "300 soldiers at %d: %d vs %d" % [side, moved.x, still.x])


func test_standing_still_in_the_middle_is_not_pinned_to_the_cap() -> void:
	var still := _jump(300, 0.0, false)
	assert_lt(still.x, floori(still.y * 0.2), "the loss comes from the circle, not the cap")


func test_phase_two_stays_dodgeable() -> void:
	var still := _jump(150, 0.0, false, 1)
	var moved := _jump(150, 0.0, true, 1)
	assert_lt(moved.x, still.x * 0.7)
	assert_eq(_jump(30, 1.0, true, 1).x, 0, "a small army still clears it from the wall")
