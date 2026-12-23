extends GutTest
## The army wired into the running game (P4-A6.1): what the sim reports reaches the drawn soldiers
## through BattleApp and BattleView themselves. Each of these fails when its wiring is cut.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")
const DT := SimWorld.DT

var _app: BattleApp
var _army: ArmyView


func before_each() -> void:
	_app = BATTLE_SCENE.instantiate() as BattleApp
	add_child_autofree(_app)
	await wait_process_frames(2)
	_app.set_process(false)
	_army = _app.get_node("BattleView/Army") as ArmyView
	_play(_world(1))


func _world(soldiers: int) -> SimWorld:
	var config := RunConfig.new(7, RunConfig.Mode.BATTLE, soldiers - 1)
	return SimWorld.new(config, DataRegistry.load_dir())


func _play(world: SimWorld) -> void:
	_app._world = world
	_app._view.bind(world)
	_app._accumulator = 1e-4


func _boss_fight(field: int, reserve: int, attack: int) -> void:
	_app._queued_boss = true
	_app._queued_army = Vector2i(field, reserve)
	_app.boss_attack = attack


## Frames of the app until a blow throws somebody; `watch` runs before each. True if it did.
func _until_somebody_flies(watch: Callable) -> bool:
	for k in 1200:
		watch.call()
		_app._process(DT)
		var bodies := _army.mapper.bodies
		var last := bodies.count - 1
		if last >= 0 and bodies.time[last] == 0.0 and bodies.air[last] > 0.0:
			return true
	return false


func test_shots_reach_the_drawn_guns() -> void:
	var fired := false
	for k in 30:
		_app._process(DT)
		fired = fired or _army.mapper.frame.kick[0] == 1.0
	assert_true(fired, "a figure recoils")
	assert_eq(_army.renderer.clip(), SoldierModel.Clip.RUN_AIM)
	var bullets: EntityRenderer = null
	for child in _app.get_node("BattleView").get_children():
		if child is EntityRenderer and (child as EntityRenderer).max_visible > 0:
			bullets = child as EntityRenderer
	assert_same(bullets.gun_line, _army.gun_line, "bullets come out of the drawn guns")


func test_blows_strike_down_who_stands_in_the_warned_area_and_the_rest_hold() -> void:
	for attack: int in [BossAttack.Force.CHARGE, BossAttack.Force.JUMP, BossAttack.Force.SMASH]:
		_play(_world(1))
		_boss_fight(200, 0, attack)
		var stood := {}
		var remember := func() -> void:
			stood.clear()
			for i in _army.mapper.frame.standing:
				var frame := _army.mapper.frame
				stood[frame.id[i]] = Vector2(frame.x[i], frame.z[i])
		assert_true(_until_somebody_flies(remember), "attack %d lands" % attack)
		var blow := ArmyBlow.landed(_app.world().boss)
		var bodies := _army.mapper.bodies
		for k in bodies.count:
			# One the enemies of the road took before.
			if bodies.time[k] > 0.0:
				continue
			var at: Vector2 = stood[bodies.id[k]]
			assert_lt(blow.outside(at.x, at.y), 0.3, "attack %d, body at %s" % [attack, at])
			assert_gt(bodies.air[k], 0.0, "thrown clear, attack %d" % attack)
		var before := _army.mapper.figures.last_z.duplicate()
		for k in 10:
			_app._process(DT)
		for slot in _army.mapper.figures.count:
			var h := _army.mapper.figures.slot_figure[slot]
			assert_eq(_army.mapper.figures.last_z[h], before[h], "the others hold for a moment")


func test_the_reinforcement_marches_in_from_behind() -> void:
	_boss_fight(30, 300, BossAttack.Force.CHARGE)
	for k in 30:
		_app._process(DT)
	var state := SimTestKit.state(_app.world())
	for i in state.soldiers.count:
		state.soldiers.hp[i] = 0.0
	_app._process(DT)
	assert_true(_app.world().boss.rescue_used)
	_app._process(DT)
	var frame := _army.mapper.frame
	var h := _army.mapper.figures.slot_figure[0]
	assert_gt(frame.z[0] - _army.mapper.figures.last_z[h], 2.0)


func test_figures_turn_towards_the_boss() -> void:
	_boss_fight(60, 0, BossAttack.Force.CHARGE)
	_app.boss_hold = true
	for k in 90:
		_app._process(DT)
	var state := SimTestKit.state(_app.world())
	for side: float in [3.0, -3.0]:
		for k in 60:
			state.boss_x = side
			state.boss_z = -6.0
			_app._process(DT)
		var buffer := _army.renderer.multimesh.buffer
		# Where the instance's basis sends -z, the way a figure faces.
		var ahead := Vector2(-buffer[2], -buffer[10])
		assert_gt(ahead.x * side, 0.1, "boss at x %s" % side)
		assert_lt(ahead.y, 0.0)
