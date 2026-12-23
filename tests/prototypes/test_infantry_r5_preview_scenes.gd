extends GutTest
## What the owner does while a scenario of the R5 prototype plays (P4-A6.0-R5-3): changing the
## road, the army's size or a switch under it, and who shoots when.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Show := preload("res://prototypes/infantry/r5/r5_stage_show.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")
const STEP := 1.0 / 60.0

var _stage: Stage


func before_each() -> void:
	Models.folder = "res://no_such_folder/"
	var preview: Preview = (load(PREVIEW) as PackedScene).instantiate()
	preview.manual = true
	add_child_autofree(preview)
	Models.folder = Models.FOLDER
	_stage = preview.stage()


func _play(frames: int) -> void:
	for i in frames:
		_stage.step(STEP)


func test_the_volley_scenario_is_one() -> void:
	_stage.play(&"volley")
	var together := 0
	while _stage.is_playing():
		_stage.step(STEP)
		var shots := _stage.army.real.shot_count
		assert_true(shots == 0 or shots == 100, "all or nobody, not %d" % shots)
		together += int(shots == 100)
	assert_gt(together, 10)
	assert_false(_stage.volleys, "the switch in the menu stays as it was")
	assert_lt(_most_shots(60), 30, "and everybody shoots for himself again")


func test_newcomers_do_not_shoot_all_at_once() -> void:
	_stage.play(&"grow_100_300")
	assert_lt(_most_shots(60 * 5), 40)
	_stage.play(&"refills")
	assert_lt(_most_shots(60 * 5), 25, "nor those from the reserve")


func _most_shots(frames: int) -> int:
	var most := 0
	for i in frames:
		_stage.step(STEP)
		most = maxi(most, _stage.army.real.shot_count)
	return most


func test_a_scenario_goes_on_in_the_other_environment() -> void:
	_stage.set_env(Stage.Env.LANE)
	_stage.play(&"boss_jump")
	while _stage.acts._act != Show.Act.JUMP:
		_stage.step(STEP)
	_stage.set_env(Stage.Env.LANE)
	_stage.set_env(Stage.Env.ISLAND)
	_stage.step(STEP)
	assert_eq(_stage.acts._act, Show.Act.JUMP, "the boss is still in the air")
	assert_true(_stage.lane.props._rig.visible)
	while _stage.army.real_count() == 200:
		_stage.step(STEP)
	assert_true(_stage.lane.warnings._flash_disc.visible, "and lands with a circle")
	assert_false(_stage.lane.warnings._flash_box.visible)
	_stage.acts.start_busy()
	_stage.set_env(Stage.Env.LANE)
	assert_true(_stage.acts.busy)


func test_a_warning_goes_with_its_switch() -> void:
	_stage.play(&"boss_charge", true)
	while _stage.acts._act != Show.Act.WARN_CHARGE:
		_stage.step(STEP)
	_play(10)
	assert_true(_stage.lane.warnings.strip.visible)
	_stage.acts.warnings_on = false
	assert_false(_stage.lane.warnings.strip.visible)
	_play(5)
	assert_false(_stage.lane.warnings.strip.visible)


## The busy scene once kept the aim of the attack before it: he charged down the middle and the
## strip lay on the right.
func test_the_busy_scene_warns_where_its_boss_attacks() -> void:
	for id: StringName in [&"boss_charge", &"boss_jump"]:
		_stage.restart(30)
		_stage.step(STEP, 2.5)
		_play(60)
		_stage.play(id, true)
		while _stage.is_playing():
			_stage.step(STEP)
		assert_gt(_stage.acts._aim_x, 1.0, "%s was off centre" % id)
		_stage.acts.start_busy()
		var seen := [0, 0]
		for i in int(Show.ROUND * 60.0):
			_stage.step(STEP)
			var warnings := _stage.lane.warnings
			var boss_x: float = _stage.lane.props._rig.position.x
			if warnings.strip.visible:
				seen[0] += 1
				assert_almost_eq(warnings.strip.position.x, boss_x, 0.01)
			if warnings.marks.circle.visible:
				seen[1] += 1
				assert_almost_eq(warnings.marks.circle.position.x, boss_x, 0.01)
		assert_gt(seen[0], 30, "a charge")
		assert_gt(seen[1], 30, "and a jump")


## The clip leans back furthest from its third frame on.
func test_the_white_of_a_hit_is_gone_before_the_strongest_pose() -> void:
	assert_gt(Troops.flash_after(0.0), 0.4, "it does flash")
	assert_lt(Troops.flash_after(1.0 / 30.0), 0.2)
	assert_eq(Troops.flash_after(2.2 / 30.0), 0.0)
	assert_eq(Troops.flash_after(-0.1), 0.0, "not before the hit")


func test_a_chosen_size_holds_against_a_scenario() -> void:
	_stage.play(&"refills")
	_play(60)
	_stage.set_count(10)
	_play(60 * 8)
	assert_eq(_stage.army.real_count(), 10)
	_stage.play(&"refills")
	_play(60)
	_stage.play(&"gate", true)
	assert_eq(ArmyOps.reserve_total(_stage.army.real.state), 0)
	_stage.set_count(50)
	assert_true(_stage.is_playing(), "a gate on the way stays")


func test_recoil_is_drawn_and_moves_nobody() -> void:
	var scene := Fixture.scene()
	var bank := Bank.new()
	bank.build(scene)
	scene.free()
	_stage.models.adopt(Models.Model.STANDARD, bank)
	_stage.set_model(Models.Model.STANDARD)
	_stage.set_anim(Troops.Anim.SHOOT)
	_stage.restart(10)
	_play(5)
	var r5 := _stage.troops.r5()
	assert_almost_eq(r5.recoil, Troops.RECOIL, 0.001)
	assert_eq(r5.recoil_at(0.0, 1.0), 0.0, "the feet stay")
	assert_almost_eq(r5.recoil_at(0.7, 1.0), Troops.RECOIL, 0.001)
	var frame := _stage.army.frame
	var z := frame.z.slice(0, 10)
	_play(60)
	assert_eq(frame.z.slice(0, 10), z)
	_stage.restart(300)
	_play(5)
	assert_almost_eq(r5.recoil, Troops.RECOIL_IN_CROWD, 0.001)
	_stage.set_volleys(true)
	_play(5)
	assert_almost_eq(r5.recoil, Troops.RECOIL, 0.001)


func test_the_side_view_sees_the_boots_over_the_hedge() -> void:
	_stage.set_mode(Rules.Mode.C4)
	_stage.view = Stage.View.SIDE
	for n: int in [1, 30, 100, 300]:
		_stage.set_count(n)
		_play(60)
		var eye := _stage.camera.position
		var near := _stage.army.frame.squad_x + _stage.army.extent().x
		var over := eye.y * (5.6 - near) / (eye.x - near)
		assert_true(eye.x < 5.6 or over > 1.2, "%d soldiers: %.2f m over the hedge" % [n, over])
