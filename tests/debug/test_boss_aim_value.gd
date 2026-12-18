extends GutTest
## Moving still pays with aim on (P4-A3, Codex's control experiment): on the real data, the same
## army fights the same boss for FIGHT seconds (no losses, the boss cannot die) while the squad
## keeps in front of the boss, keeps 3 m off to its side, or weaves across the lane the whole
## time. Up to the formal limit (20°), keeping in front must still deal clearly more damage per
## second than the other two, or the player's movement would stop mattering. At 30° it need only
## stay ahead: there 3 m aside keeps about 90% of the damage, which is the measured reason 30° was
## not chosen (GAME_BALANCE.md 16.8), not something the test should hide. The table is printed for
## GAME_BALANCE.md 16.

enum Play { FRONT, ASIDE, WEAVE }

const ANGLES: Array[float] = [0.0, 15.0, 20.0, 30.0]
const SIZES: Array[int] = [40, 150]
const FIGHT := 12.0
## Keeping in front must deal at least this much more than the others, up to CLEAR_UP_TO degrees.
const MARGIN := 1.1
const CLEAR_UP_TO := 20.0


## Damage per second the boss takes in FIGHT seconds after it has walked in.
func _dps(soldiers: int, aim_deg: float, play: Play) -> float:
	var reg := DataRegistry.load_dir()
	var w := SimWorld.new(RunConfig.new(17), reg)
	var st := SimTestKit.state(w)
	ArmyOps.add_soldiers(st, 0, soldiers - 1)
	st.weapon_tier = 2
	var input := SimInput.new()
	input.skip_to_boss = true
	input.invincible = true
	input.boss_aim_deg = aim_deg
	w.step(input)
	input.skip_to_boss = false
	st.boss_max_hp = 1e12
	st.boss_hp = 1e12
	var step := Bot.MAX_SPEED * SimWorld.DT
	var half := w.lane_width * 0.5
	var start := -1.0
	var steps := 0
	while steps < roundi(FIGHT / SimWorld.DT):
		var target := w.boss.x
		match play:
			Play.ASIDE:
				target = w.boss.x + (3.0 if w.boss.x < 0.0 else -3.0)
			Play.WEAVE:
				target = half * (1.0 if int(w.step_index / 90.0) % 2 == 0 else -1.0)
		input.lateral = clampf(target - w.squad_x, -step, step)
		w.step(input)
		SimTestKit.drain(w)
		if w.boss.state == BossSim.State.ENTER:
			continue
		if start < 0.0:
			start = w.boss.hp
		steps += 1
	return (start - w.boss.hp) / FIGHT


func test_keeping_in_front_still_deals_more_at_every_angle() -> void:
	var lines := PackedStringArray(["| 人數 | 角度 | 正對 | 偏離 3 m | 持續閃避 | 偏離÷正對 | 閃避÷正對 |"])
	lines.append("| --- | --- | --- | --- | --- | --- | --- |")
	for soldiers in SIZES:
		for deg in ANGLES:
			var front := _dps(soldiers, deg, Play.FRONT)
			var aside := _dps(soldiers, deg, Play.ASIDE)
			var weave := _dps(soldiers, deg, Play.WEAVE)
			lines.append(
				(
					"| %d | %d° | %.0f | %.0f | %.0f | %.2f | %.2f |"
					% [soldiers, deg, front, aside, weave, aside / front, weave / front]
				)
			)
			var margin := MARGIN if deg <= CLEAR_UP_TO else 1.0
			assert_gt(
				front,
				aside * margin,
				"%d soldiers, %d°: in front beats 3 m aside" % [soldiers, deg]
			)
			assert_gt(
				front, weave * margin, "%d soldiers, %d°: in front beats weaving" % [soldiers, deg]
			)
	gut.p("\n".join(lines))
