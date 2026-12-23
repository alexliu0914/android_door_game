class_name BattleApp
extends Node3D
## Root of scenes/battle.tscn. Owns the run: loads data, creates the SimWorld, steps it on a
## fixed 1/60 s clock (ARCHITECTURE.md 4.1), and connects view, HUD, result screen and debug
## menu. A new run, after the result screen or when switching to the stress test, gets a fresh
## seed. Runs on its own or under MainApp, which listens to menu_requested.

## The result screen's main-menu button was pressed.
signal menu_requested

const MAX_STEPS_PER_FRAME := 8
const MAX_FRAME_DELTA := 0.25

var game_speed: float = 1.0
## The player's settings. MainApp hands its own in before adding the scene; on its own the scene
## uses the defaults.
var settings := GameSettings.new()
var invincible: bool = false
## Debug Menu (P4-A): forced BossAttack.Force and a boss that stays put between attacks.
var boss_attack: int = BossAttack.Force.AUTO
var boss_hold: bool = false
## Debug Menu (P4-A3): the boss-fight aim limit in degrees, -1 for battle.json's.
var boss_aim_deg: float = -1.0

var _registry: DataRegistry
var _world: SimWorld
var _sim_input := SimInput.new()
var _events := SimEventBuffer.new()
var _perf := PerfMonitor.new()
var _seeds := RandomNumberGenerator.new()
var _accumulator: float = 0.0
var _queued_spawns: int = 0
var _queued_gate_row: bool = false
var _queued_boss: bool = false
var _queued_phase: int = -1
var _queued_time: float = -1.0
## Debug Menu (P4-A5): the army to set this step, [field, reserve]; x < 0 for none.
var _queued_army := Vector2i(-1, -1)

@onready var _view: BattleView = $BattleView
@onready var _input: InputAdapter = $InputAdapter
@onready var _hud: BattleHud = $BattleHud
@onready var _result: ResultPanel = $ResultPanel
@onready var _debug: DebugMenu = $DebugMenu
@onready var _overlay: DebugOverlay = $DebugOverlay


func _ready() -> void:
	_registry = DataRegistry.load_dir()
	if not _registry.is_valid():
		# Bad data must stop the game at startup with the reason, never mid-battle.
		for error in _registry.errors:
			push_error(error)
		_overlay.show_error("data/ 驗證失敗：\n" + "\n".join(_registry.errors))
		set_process(false)
		return
	_view.setup(_registry)
	_seeds.randomize()
	_hud.stress_toggled.connect(_toggle_stress)
	_result.restart_requested.connect(func() -> void: start_run(RunConfig.Mode.BATTLE))
	_result.menu_requested.connect(func() -> void: menu_requested.emit())
	if is_instance_valid(_debug):
		_debug.speed_selected.connect(func(s: float) -> void: game_speed = s)
		_debug.invincible_toggled.connect(func(on: bool) -> void: invincible = on)
		_debug.spawn_requested.connect(func(n: int) -> void: _queued_spawns += n)
		_debug.gate_row_requested.connect(func() -> void: _queued_gate_row = true)
		_debug.boss_requested.connect(func() -> void: _queued_boss = true)
		_debug.boss_attack_selected.connect(func(f: int) -> void: boss_attack = f)
		_debug.boss_hold_toggled.connect(func(on: bool) -> void: boss_hold = on)
		_debug.boss_aim_selected.connect(func(deg: float) -> void: boss_aim_deg = deg)
		_debug.boss_phase_requested.connect(func(p: int) -> void: _queued_phase = p)
		_debug.boss_time_requested.connect(_queue_boss_time)
		_debug.army_requested.connect(func(f: int, r: int) -> void: _queued_army = Vector2i(f, r))
		_debug.stress_toggled.connect(_toggle_stress)
	get_viewport().size_changed.connect(_update_screen)
	_update_screen()
	settings.changed.connect(_apply_settings)
	_apply_settings()
	start_run(RunConfig.Mode.BATTLE)


## A new run with a new seed, on the level of the run before (the first level at startup).
func start_run(mode: RunConfig.Mode) -> void:
	var level_id := _world.level.level_id if _world != null else ""
	_world = SimWorld.new(RunConfig.new(_seeds.randi(), mode, 0, level_id), _registry)
	_view.bind(_world)
	_hud.bind(_world, _perf)
	if is_instance_valid(_debug):
		_debug.bind(_perf, _world)
	_result.visible = false
	_accumulator = 0.0
	_queued_spawns = 0
	_queued_gate_row = false
	_queued_boss = false
	_queued_phase = -1
	_queued_time = -1.0
	_queued_army = Vector2i(-1, -1)
	_events.clear()
	_perf.reset()


func world() -> SimWorld:
	return _world


func _process(delta: float) -> void:
	# A boss phase change holds the sim clock for a moment (presentation only, see BattleView).
	if not _view.in_hitstop():
		_accumulator += minf(delta, MAX_FRAME_DELTA) * game_speed
	var steps := 0
	while _accumulator >= SimWorld.DT and steps < MAX_STEPS_PER_FRAME:
		_sim_input.lateral = _input.consume_lateral_delta(SimWorld.DT)
		_sim_input.spawn_enemies = _queued_spawns
		_sim_input.spawn_gate_row = _queued_gate_row
		_sim_input.skip_to_boss = _queued_boss
		_sim_input.invincible = invincible
		_sim_input.boss_attack = boss_attack
		_sim_input.boss_hold = boss_hold
		_sim_input.boss_aim_deg = boss_aim_deg
		_sim_input.boss_phase_to = _queued_phase
		_sim_input.boss_time_to = _queued_time
		_sim_input.army_field = _queued_army.x
		_sim_input.army_reserve = _queued_army.y
		_queued_army = Vector2i(-1, -1)
		_queued_phase = -1
		_queued_time = -1.0
		_queued_spawns = 0
		_queued_gate_row = false
		_queued_boss = false
		var t0 := Time.get_ticks_usec()
		_world.step(_sim_input)
		_perf.add_step(Time.get_ticks_usec() - t0)
		_accumulator -= SimWorld.DT
		steps += 1
	if steps == MAX_STEPS_PER_FRAME:
		# Falling behind: drop the backlog instead of spiralling into ever longer frames.
		_accumulator = minf(_accumulator, SimWorld.DT)
	var t1 := Time.get_ticks_usec()
	# A finished run no longer steps, so there is nothing to interpolate towards.
	var running := _world.phase == SimWorld.Phase.RUNNING or _world.phase == SimWorld.Phase.BOSS
	_events = _world.drain_events(_events)
	_view.render(_accumulator / SimWorld.DT if running else 1.0, _events)
	_view.consume_events(_events, delta)
	_hud.consume_events(_events)
	# The camera eases back as the army grows, which changes how far a finger drag reaches.
	_update_drag_scale()
	_perf.end_frame(delta, Time.get_ticks_usec() - t1, _view.army_usec)
	_hud.refresh()
	if is_instance_valid(_debug):
		_debug.refresh(game_speed)
	var over := _world.phase == SimWorld.Phase.LOST or _world.phase == SimWorld.Phase.WON
	if over and not _result.visible:
		_result.show_result(_world, menu_requested.get_connections().size() > 0)


## Debug (P4-A2): the boss's clock to the start of the time pressure, or of the full enrage.
func _queue_boss_time(full: bool) -> void:
	var boss := _world.boss
	_queued_time = boss.enrage_full_at if full else boss.enrage_after


func _toggle_stress() -> void:
	var stress := _world.mode == RunConfig.Mode.STRESS
	start_run(RunConfig.Mode.BATTLE if stress else RunConfig.Mode.STRESS)


## Settings take effect at once, also in the middle of a run. Volume and vibration are global.
func _apply_settings() -> void:
	_update_drag_scale()
	_view.set_damage_numbers(settings.damage_numbers)
	_view.set_quality(settings.quality == GameSettings.Quality.HIGH)
	Haptics.enabled = settings.vibration
	var master := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(master, settings.master_volume <= 0.0)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(settings.master_volume, 0.001)))


## The camera picks its framing for the screen, its safe area and the HUD's height.
func _update_screen() -> void:
	var v := get_viewport()
	var size := v.get_visible_rect().size
	_view.set_screen(size, UiKit.safe_top(v), UiKit.safe_bottom(v), _hud.covered_height())
	_update_drag_scale()


## The camera sets how far a pixel reaches at the squad; sensitivity scales that.
func _update_drag_scale() -> void:
	var scale := _view.drag_scale()
	if scale > 0.0:
		_input.drag_scale = scale * settings.sensitivity
