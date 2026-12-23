extends GutTest
## The stage of the R5 prototype (P4-A6.0-R5-3): army, models, scenarios and thumb joined.
## Everything can be switched at any moment, nobody jumps, and the same scenario plays the same.

const PREVIEW := "res://prototypes/infantry/r5/r5_preview.tscn"
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const Fixture := preload("res://tests/prototypes/r5_fixture.gd")
const Menu := preload("res://prototypes/infantry/r5/r5_menu.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Preview := preload("res://prototypes/infantry/r5/r5_preview.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Scenarios := preload("res://prototypes/infantry/r5/r5_scenarios.gd")
const Stage := preload("res://prototypes/infantry/r5/r5_stage.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")
const STEP := 1.0 / 60.0

var _bank: Bank
var _preview: Preview
var _stage: Stage


func before_all() -> void:
	Models.folder = "res://no_such_folder/"
	var scene := Fixture.scene()
	_bank = Bank.new()
	_bank.build(scene)
	scene.free()


func after_all() -> void:
	Models.folder = Models.FOLDER


func before_each() -> void:
	_preview = (load(PREVIEW) as PackedScene).instantiate()
	_preview.manual = true
	add_child_autofree(_preview)
	_stage = _preview.stage()
	for model: Models.Model in [Models.Model.LITE, Models.Model.STANDARD]:
		_stage.models.adopt(model, _bank)
	_stage.set_model(Models.Model.STANDARD)


func _play(frames: int) -> void:
	for i in frames:
		_stage.step(STEP)


func test_every_army_size_in_every_mode_with_every_model() -> void:
	for model: Models.Model in [Models.Model.R2, Models.Model.LITE, Models.Model.STANDARD]:
		_stage.set_model(model)
		for mode: Rules.Mode in [Rules.Mode.BASELINE, Rules.Mode.C2, Rules.Mode.C4]:
			_stage.set_mode(mode)
			for n in Menu.COUNTS:
				_stage.set_count(n)
				# In the middle of growing, shrinking and walking on purpose.
				_play(2)
				assert_eq(_stage.army.real_count(), n)
				assert_eq(_stage.army.frame.figure_count, Rules.drawn_count(n, mode))
	var shown := _stage.troops.r5().multimesh.visible_instance_count
	assert_eq(shown, _stage.troops.drawn)


func test_wild_switching_never_breaks_a_frame() -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	for i in 240:
		match dice.randi_range(0, 9):
			0:
				_stage.set_count(Menu.COUNTS[dice.randi_range(0, 7)])
			1:
				_stage.set_mode(dice.randi_range(0, 2) as Rules.Mode)
			2:
				_stage.set_model(dice.randi_range(0, 2) as Models.Model)
			3:
				_stage.set_env(dice.randi_range(0, 1) as Stage.Env)
			4:
				_stage.set_anim(dice.randi_range(0, 5) as Troops.Anim)
			5:
				_stage.play(Scenarios.IDS[dice.randi_range(0, 13)], dice.randi_range(0, 1) == 1)
			6:
				_stage.lose(25)
		_stage.step(dice.randf_range(0.004, 0.05), dice.randf_range(-0.4, 0.4))
	var army := _stage.army
	assert_eq(army.frame.figure_count, Rules.drawn_count(army.real_count(), army.mode()))
	assert_true(_stage.camera.transform.is_finite())


func test_figures_keep_their_places_and_steps_when_others_join() -> void:
	_stage.set_mode(Rules.Mode.C2)
	_stage.restart(100)
	_play(30)
	var before := _shown()
	_stage.set_count(150)
	_stage.step(0.0)
	var after := _shown()
	for id: int in before:
		assert_true(after.has(id), "figure %d stays" % id)
		var moved: Vector3 = after[id] - before[id]
		assert_almost_eq(moved.length(), 0.0, 0.001, "figure %d does not jump" % id)


func test_changing_model_moves_nobody() -> void:
	_stage.restart(100)
	_play(30)
	var before := _shown()
	_stage.set_model(Models.Model.LITE)
	_stage.step(0.0)
	assert_eq(_shown(), before)


func _shown() -> Dictionary:
	var frame := _stage.army.frame
	var out := {}
	for i in frame.figure_count:
		out[frame.id[i]] = Vector3(frame.x[i], frame.z[i], _stage.troops.phase_of(i))
	return out


func test_restart_rewinds_the_clip() -> void:
	_stage.restart(30)
	_stage.step(STEP)
	var first := _shown()
	_play(47)
	assert_ne(_shown(), first)
	_stage.restart(30)
	_stage.step(STEP)
	assert_eq(_shown().values(), first.values(), "the same phases in the same places")


func test_a_scenario_replays_alike() -> void:
	var runs: Array[Array] = []
	for take in 2:
		_stage.play(&"boss_jump")
		_play(200)
		runs.append([_stage.army.real_count(), _shown().values(), _stage.lane.bullets.live])
	assert_lt(runs[0][0], 200, "the jump took soldiers")
	assert_eq(runs[0], runs[1])


func test_scenarios_run_to_their_end_and_give_the_stage_back() -> void:
	_stage.set_anim(Troops.Anim.IDLE)
	for id in Scenarios.IDS:
		_stage.play(id)
		assert_true(_stage.is_playing())
		var most := 60 * 14
		while _stage.is_playing() and most > 0:
			_stage.step(STEP)
			most -= 1
		assert_gt(most, 0, "%s ends" % id)
		assert_eq(_stage.troops.anim, Troops.Anim.IDLE, "the chosen clip comes back")
		assert_false(_stage.army.real.firing)


func test_the_gate_counts_for_the_side_the_player_takes() -> void:
	_stage.restart(60)
	_stage.play(&"gate", true)
	assert_eq(_stage.army.real_count(), 60, "nobody is put back to the start")
	for i in 60 * 8:
		_stage.step(STEP, -0.05)
	assert_eq(_stage.army.real_count(), 40)
	_stage.restart(60)
	_stage.play(&"gate", true)
	for i in 60 * 8:
		_stage.step(STEP, 0.05)
	assert_eq(_stage.army.real_count(), 100)


func test_dragging_is_relative_and_never_runs_past_the_wall() -> void:
	_stage.restart(30)
	_stage.step(STEP, 0.5)
	assert_almost_eq(_stage.army.target_x, 0.5, 0.001)
	for i in 100:
		_stage.step(STEP, 0.5)
	var wall := _stage.army.target_x
	assert_lt(wall, 4.5)
	_stage.step(STEP, -0.5)
	assert_almost_eq(_stage.army.target_x, wall - 0.5, 0.05, "the way back starts at once")
	var pixels := _stage.plan.screen.x
	assert_gt(_stage.drag_scale() * pixels, 6.0, "the screen is wider than the squad's lane")


func test_the_army_keeps_up_with_the_fastest_thumb() -> void:
	for mode: Rules.Mode in [Rules.Mode.BASELINE, Rules.Mode.C2, Rules.Mode.C4]:
		_stage.set_mode(mode)
		_stage.restart(60)
		_play(120)
		var frame := _stage.army.frame
		var before := frame.x.slice(0, frame.figure_count)
		# 60 m/s to one side, the way back and there again.
		for lateral: float in [1.0, -1.0, 1.0]:
			_stage.step(STEP, lateral)
		_play(1)
		assert_almost_eq(frame.squad_x, 1.0, 0.001, "one step of the game later, mode %d" % mode)
		for k in before.size():
			assert_almost_eq(frame.x[k] - before[k], 1.0, 0.02, "with every man")


func test_a_scenario_still_slides_to_its_place() -> void:
	_stage.restart(30)
	_stage.army.target_x = 2.0
	_play(3)
	assert_between(_stage.army.frame.squad_x, 0.1, 0.5)


func test_growing_and_losing_end_by_themselves() -> void:
	_stage.restart(100)
	_stage.growing = true
	_play(60 * 4)
	assert_eq(_stage.army.real_count(), 300)
	assert_false(_stage.growing)
	_stage.set_count(30)
	_stage.losing = true
	_play(60 * 4)
	assert_eq(_stage.army.real_count(), Stage.LEAST)
	assert_false(_stage.losing)


func test_shots_leave_the_drawn_guns() -> void:
	_stage.restart(1)
	var bullets := _stage.lane.bullets
	var most := 60
	while bullets.live == 0 and most > 0:
		_stage.step(STEP)
		most -= 1
	assert_eq(bullets.live, 1)
	var frame := _stage.army.frame
	var at := bullets.bullet_at(0)
	assert_lt(absf(at.x - frame.x[0]), 0.6)
	assert_lt(at.z, frame.z[0] + 0.6)
	_stage.bullets_on = false
	bullets.clear()
	_play(60)
	assert_eq(bullets.live, 0, "the switch stops bullets and flashes")


func test_volleys_fire_together() -> void:
	_stage.set_volleys(true)
	_stage.restart(30)
	_play(10)
	var timers := _stage.army.real.soldiers.fire_timer
	for i in 30:
		assert_eq(timers[i], timers[0])
	_stage.set_volleys(false)
	var different := {}
	for i in 30:
		different[snappedf(timers[i], 0.001)] = true
	assert_gt(different.size(), 20)


func test_overlay_marks_real_and_drawn() -> void:
	_stage.set_mode(Rules.Mode.C2)
	_stage.restart(300)
	_stage.overlay.visible = true
	_play(30)
	assert_eq(_stage.overlay.mark_count(), 450)
	assert_gt(_stage.overlay.error.y, _stage.overlay.error.x)
	assert_lt(_stage.overlay.error.y, 1.0)
