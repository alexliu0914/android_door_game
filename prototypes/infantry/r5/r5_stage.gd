extends Node3D
## The R5 preview without its buttons: army, renderers, camera, the two environments and the
## scenarios joined, with one setter for every choice on the phone. step(delta, lateral) plays one
## frame; the preview calls it with the thumb's movement, the tests and the capture tool with a
## fixed step. Same calls and same steps give the same picture.

enum Env { LANE, ISLAND }
enum View { GAME, FRONT, SIDE, BACK, ORBIT }

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Bullets := preload("res://prototypes/infantry/r5/r5_bullets.gd")
const CameraPlan := preload("res://prototypes/infantry/r5/r5_camera.gd")
const Flash := preload("res://prototypes/infantry/r5/r5_stage_flash.gd")
const Island := preload("res://prototypes/infantry/r5/r5_island.gd")
const Lane := preload("res://prototypes/infantry/r5/r5_lane.gd")
const LaneBase := preload("res://prototypes/infantry/r5/r5_lane_base.gd")
const Live := preload("res://prototypes/infantry/r5/r5_stage_live.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Overlay := preload("res://prototypes/infantry/r5/r5_overlay.gd")
const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")
const Show := preload("res://prototypes/infantry/r5/r5_stage_show.gd")
const Troops := preload("res://prototypes/infantry/r5/r5_stage_troops.gd")

const START_COUNT := 100
## The close-up camera: field of view across, and degrees about the soldier for each View.
const ORBIT_FOV := 24.0
const VIEW_YAW: Array[float] = [180.0, 0.0, 90.0, 180.0, 0.0]
## The hedge beside the road: metres from the middle and up. A big army moves the side view behind
## it, so that camera rises until it sees the nearest boots. LEAST_ROOM keeps it from ending up
## overhead when the army leans on the wall.
const HEDGE := Vector2(5.8, 1.5)
const LEAST_ROOM := 1.5
const SWAY_SECONDS := 6.0
## 快速擴編 and 連續陣亡: soldiers a second, and how many are left standing at the end.
const GROW_RATE := 75.0
const LOSS_RATE := 11.0
const LEAST := 10

## The choices. Change them through the setters.
var model: Models.Model = Models.Model.R2
var env: Env = Env.ISLAND
var view: View = View.GAME
var anim: Troops.Anim = Troops.Anim.RUN_SHOOT
var volleys: bool = false
var bullets_on: bool = true
var animated: bool = true
var between_frames: bool = true
var normal_map: bool = true
var half_textures: bool = false
## Close-up camera: degrees about the soldier (0 looks at its face), metres away, metres up.
var orbit := Vector3(0.0, 2.5, 0.9)
## Slides the army from wall to wall by itself (performance tests).
var sway: bool = false
var growing: bool = false
var losing: bool = false
## The scenario under way or the last one played; null after a restart.
var scenario: Live
## Microseconds the last step() took on the processor.
var step_usec: int = 0

var models: Models
var army: Army
var plan: CameraPlan
var troops: Troops
## The boss, gates and warnings of a scenario.
var acts: Show
var overlay: Overlay
var camera: Camera3D
var lane: LaneBase

var _lanes: Array[LaneBase] = []
var _owed: float = 0.0
var _clock: float = 0.0
var _seed: int = 1


func _init(rng_seed: int = 1) -> void:
	_seed = rng_seed


func _ready() -> void:
	var registry := DataRegistry.load_dir()
	models = Models.new()
	army = Army.new(_seed)
	plan = CameraPlan.new()
	for made: LaneBase in [Lane.new(), Island.new()]:
		_lanes.append(made)
		add_child(made)
		made.setup(registry.battle, registry)
	Flash.soften(_lanes[Env.LANE].bullets, Bullets.FLASH_SIZE)
	Flash.soften(_lanes[Env.ISLAND].bullets, Bullets.STREAK_FLASH_SIZE)
	troops = Troops.new()
	troops.name = "Troops"
	add_child(troops)
	troops.setup(models)
	acts = Show.new()
	overlay = Overlay.new()
	overlay.name = "Overlay"
	overlay.visible = false
	add_child(overlay)
	overlay.setup(registry.units[registry.battle.squad_unit].radius)
	camera = Camera3D.new()
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = CameraPlan.FOV
	camera.far = 200.0
	add_child(camera)
	set_env(env)
	set_model(models.first_choice())
	set_mode(Rules.Mode.C4)
	restart(START_COUNT)


## Everything back to the first moment, with `count` soldiers (0: as many as stand now).
func restart(count: int = 0) -> void:
	scenario = null
	growing = false
	losing = false
	acts.clear()
	_apply_volley()
	army.reset(count if count > 0 else maxi(army.real_count(), 1))
	_clock = 0.0
	_apply_anim()
	troops.rewind(army)
	plan.reset()


## False when there is no such model; the one shown stays (models.problem() says why).
func set_model(wanted: Models.Model) -> bool:
	if not models.has(wanted):
		return false
	model = wanted
	troops.set_model(wanted)
	set_effects()
	return true


## Hands the renderer the switches again, for example after a new model came in.
func set_effects() -> void:
	troops.r2().set_animated(animated)
	var r5 := troops.r5()
	if r5 != null:
		r5.set_animated(animated)
		r5.set_frame_blending(between_frames)
		r5.set_normal_map(normal_map)
		r5.set_half_textures(half_textures)


## Boss, gate, warnings and robots go on in the other environment.
func set_env(wanted: Env) -> void:
	env = wanted
	if lane == _lanes[wanted]:
		return
	lane = _lanes[wanted]
	for other in _lanes:
		other.set_active(other == lane)
	acts.set_lane(lane)


func set_mode(mode: Rules.Mode) -> void:
	army.set_mode(mode)
	plan.mode = mode


func set_spread(spread: float) -> void:
	plan.spread_at_30 = spread
	army.set_c4_spread(spread)


func set_anim(wanted: Troops.Anim) -> void:
	anim = wanted
	troops.authored = ""
	_apply_anim()


func set_volleys(on: bool) -> void:
	volleys = on
	troops.in_step = on
	_apply_volley()


## Grows or shrinks to n where it stands; nobody is seen to fall. 0 leaves an empty road. Ends a
## scenario with an army of its own, which would change the number again.
func set_count(n: int) -> void:
	growing = false
	losing = false
	if is_playing() and not scenario.joined():
		acts.clear()
		scenario.time = scenario.seconds
		_scenario_over()
	army.set_reserve(0)
	var more := n - army.real_count()
	if more > 0:
		army.add(more)
	elif more < 0:
		army.real.pick_scattered(-more)
		army.bury()
		army.figures.fall_count = 0


func lose(n: int) -> void:
	army.real.pick_front(mini(n, army.real_count() - 1))
	army.bury()


## Plays a scenario. `live`: on the army as it stands (boss, gate). Otherwise from the scenario's
## own start, `count` soldiers strong if above 0.
func play(id: StringName, live: bool = false, count: int = 0) -> void:
	if live:
		acts.clear()
	else:
		restart()
	growing = false
	losing = false
	scenario = Live.new(id)
	_apply_volley()
	if live:
		army.set_reserve(0)
		scenario.join(army)
	else:
		scenario.begin(army, count)
		troops.rewind(army)
		plan.reset()
	if id == &"boss_charge" or id == &"boss_jump":
		acts.enter_boss(id == &"boss_charge")
	_apply_anim()


func is_playing() -> bool:
	return scenario != null and not scenario.finished()


## Whether the road rolls and the army runs now.
func is_running() -> bool:
	if is_playing():
		return scenario.running
	return anim == Troops.Anim.RUN or anim == Troops.Anim.RUN_SHOOT


func is_shooting() -> bool:
	if is_playing():
		return scenario.shooting
	return anim == Troops.Anim.SHOOT or anim == Troops.Anim.RUN_SHOOT


## Plays one frame. `lateral` is how far the thumb moved the squad, in metres.
func step(delta: float, lateral: float = 0.0) -> void:
	var started := Time.get_ticks_usec()
	_clock += delta
	_steer(lateral)
	if is_playing():
		acts.take(scenario.advance(army, delta))
		if not is_playing():
			_scenario_over()
	else:
		_grow_or_lose(delta)
		army.advance(delta)
	acts.advance(delta)
	troops.draw(army, delta)
	if bullets_on:
		troops.fire(army, lane.bullets)
	lane.running = is_running()
	lane.advance(delta)
	if overlay.visible:
		overlay.draw(army, delta)
	_place_camera(delta)
	step_usec = Time.get_ticks_usec() - started


## Metres the squad moves for one pixel of drag, so it stays under the thumb (as BattleView).
func drag_scale() -> float:
	var depth := -(camera.transform.affine_inverse() * Vector3.ZERO).z
	return 2.0 * tan(deg_to_rad(camera.fov * 0.5)) * depth / maxf(plan.screen.x, 1.0)


## Screen size in pixels of the 1080 wide layout, and what the camera hole and gesture bar take.
func set_screen(size: Vector2, top: float, bottom: float) -> void:
	plan.screen = size
	plan.safe_top = top
	plan.safe_bottom = bottom
	plan.reset()


## Out of sight without giving anything up, while the old prototype is on the screen.
func set_shown(on: bool) -> void:
	visible = on
	for other in _lanes:
		other.set_active(on and other == lane)
	if on:
		camera.make_current()


func _steer(lateral: float) -> void:
	var limit := SquadSim.lane_limit(army.real.state) if lateral != 0.0 or sway else 0.0
	if sway:
		army.target_x = sin(_clock * TAU / SWAY_SECONDS) * limit
	elif lateral != 0.0:
		if is_playing():
			scenario.let_go()
		# Not past the wall, or the way back would first use up what the thumb overshot.
		army.target_x = clampf(army.target_x + lateral, -limit, limit)


func _apply_anim() -> void:
	var shown := anim
	if is_playing():
		shown = Troops.Anim.RUN_SHOOT if scenario.running else Troops.Anim.SHOOT
	troops.anim = shown
	army.real.firing = is_shooting()
	army.ground_speed = lane.battle.scroll_speed if is_running() else 0.0


func _apply_volley() -> void:
	army.real.set_volley(volleys or (is_playing() and scenario.volley))


func _scenario_over() -> void:
	army.set_reserve(0)
	_apply_volley()
	_apply_anim()


func _grow_or_lose(delta: float) -> void:
	if not growing and not losing:
		_owed = 0.0
		return
	_owed += delta * (GROW_RATE if growing else LOSS_RATE)
	var due := floori(_owed)
	_owed -= due
	var have := army.real_count()
	if growing:
		due = mini(due, Rules.CAPACITY - have)
		army.add(due)
		growing = have + due < Rules.CAPACITY
	else:
		due = mini(due, have - LEAST)
		if due > 0:
			lose(due)
		losing = have - due > LEAST


func _place_camera(delta: float) -> void:
	plan.follow(army.real_count(), army.extent(), army.spread(), delta)
	if view == View.GAME:
		camera.fov = CameraPlan.FOV
		camera.transform = plan.transform()
		return
	camera.fov = ORBIT_FOV
	var yaw := deg_to_rad(orbit.x if view == View.ORBIT else VIEW_YAW[view])
	var target := Vector3(army.frame.squad_x, 0.46, army.extent().y * 0.5)
	var away := orbit.y + army.extent().length() * 2.2
	var eye := target + Vector3(sin(yaw) * away, orbit.z - target.y, -cos(yaw) * away)
	if view == View.SIDE and eye.x > HEDGE.x:
		var near := army.frame.squad_x + army.extent().x
		eye.y = maxf(eye.y, HEDGE.y * (eye.x - near) / maxf(HEDGE.x - near, LEAST_ROOM))
	camera.look_at_from_position(eye, target)
