extends GutTest
## The smash on the real data is fair (P4-A2, Codex's review): 30, 100, 200 and 300 soldiers, in
## the middle and against either wall, in each of the three health phases, standing still, moving
## the right way (the greedy bot's rectangle dodge) and moving the wrong way (into the rectangle's
## middle). A small army that moves
## in time loses nobody; a big one may not get out of it, but moving the right way must take
## measurably fewer, and the cap must not make moving and standing still come out the same. The
## table is printed for GAME_BALANCE.md 15.

enum Move { STILL, RIGHT, WRONG }

const SIDES: Array[float] = [-1.0, 0.0, 1.0]
const SIZES: Array[int] = [30, 100, 200, 300]


## Soldiers the first (forced) smash knocks out, and the field it landed on. The squad first walks
## to `side` (-1 left wall, 0 middle, 1 right wall); the boss closes in until it may smash.
func _smash(soldiers: int, side: float, move: Move, phase: int = 0) -> Vector2i:
	var reg := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(9), reg)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, 0, soldiers - 1)
	var input := SimInput.new()
	input.skip_to_boss = true
	w.step(input)
	input.skip_to_boss = false
	input.boss_attack = BossAttack.Force.SMASH
	st.boss_max_hp = 1e12
	st.boss_hp = 1e12
	st.boss_phase = phase
	var bot := GreedyBot.new(reg)
	var step := Bot.MAX_SPEED * SimWorld.DT
	for k in 3600:
		var target := side * w.lane_width
		if w.boss.state == BossSim.State.TELEGRAPH:
			match move:
				Move.STILL:
					target = w.squad_x
				Move.RIGHT:
					target = bot.dodge_x(w)
				Move.WRONG:
					target = w.boss.target_x
		input.lateral = clampf(target - w.squad_x, -step, step)
		var field := w.soldier_count
		w.step(input)
		var ev := SimTestKit.drain(w)
		for i in ev.count:
			if ev.kind[i] == SimEventBuffer.Kind.BOSS_SMASH_LANDED:
				return Vector2i(int(ev.value[i]), field)
	return Vector2i(-1, 0)


func test_phase_1_matrix() -> void:
	_matrix(0)


func test_phase_2_matrix() -> void:
	_matrix(1)


func test_phase_3_matrix() -> void:
	_matrix(2)


## Every size and place of the matrix in one health phase (0-based), checked and printed.
func _matrix(phase: int) -> void:
	var ratio := DataRegistry.load_dir().bosses[0].smash_hit_ratio[phase]
	var lines := PackedStringArray(["第 %d 階段" % (phase + 1), "| 人數 | 位置 | 不動 | 正確閃避 | 錯誤方向 | 上限 |"])
	for soldiers in SIZES:
		for side in SIDES:
			var still := _smash(soldiers, side, Move.STILL, phase)
			var right := _smash(soldiers, side, Move.RIGHT, phase)
			var wrong := _smash(soldiers, side, Move.WRONG, phase)
			var cap := maxi(1, floori(still.y * ratio + 1e-6))
			var where: String = ["左牆", "中央", "右牆"][int(side) + 1]
			lines.append(
				(
					"| %d | %s | %d | %d | %d | %d |"
					% [soldiers, where, still.x, right.x, wrong.x, cap]
				)
			)
			var tag := "phase %d, %d soldiers at %s" % [phase + 1, soldiers, where]
			assert_gt(still.x, 0, tag + ": standing still is hit")
			assert_lte(still.x, cap, tag + ": never past the cap")
			assert_gte(wrong.x, right.x, tag + ": the wrong way never beats the right way")
			if soldiers <= 30:
				assert_eq(right.x, 0, tag + ": a small army gets out completely")
			else:
				assert_lt(right.x, still.x, tag + ": moving the right way takes fewer")
	print("\n".join(lines))
