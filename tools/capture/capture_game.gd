extends SceneTree
## Plays the real battle scene with a bot and keeps pictures or a film of it (P4-A6.1); started by
## tools/capture/capture.py. The game runs as in the app, BattleApp's own frame loop at a fixed 60
## frames a second, only the thumb is a bot; so a run here is the run tools/playtest.sh plays with
## the same seed. Works on a checkout of v0.1.7 too, for comparisons.
##
## The picture's size is the engine's own --resolution. Arguments (after --), all optional but out:
##   out=<dir>         pictures <name>.png and facts.jsonl
##   film=<dir>        every `every`-th frame as %05d.jpg
##   seed= bot= extra=<soldiers> seconds=<limit> every=2 quality=high|performance
##   msaa=0|2 (after quality) camera=original steer=bot|sweep|still from=<seconds before the film>
##   do=<t>:<name>=<value>;...   debug steps at a time: boss, army=field/reserve, attack=<Force>,
##                     phase=, rage=0|1, add=type/n, tier=, kill=n, gates, invincible=0|1, spawn=n
##   shots=<name>:<expression>;...  a picture the first time the expression holds. It sees w (the
##                     world), n (soldiers), t (seconds), b (w.boss), over (seconds since the end)
##                     and since(KIND) (seconds since an event of that kind, INF before the first).

const DT := 1.0 / 60.0

var _args := {
	"out": "", "film": "", "seed": "1", "bot": "greedy", "extra": "0",
	"seconds": "120", "every": "2", "quality": "high", "msaa": "", "camera": "", "steer": "bot",
	"from": "0", "do": "", "shots": "", "tail": "2.5", "hud": "1",
}
var _app: BattleApp
var _bot: Bot
var _world: SimWorld
var _input := SimInput.new()
var _film: String = ""
var _filmed: int = 0
var _facts: FileAccess
var _shots := {}
var _todo: Array = []
var _last := {}
var _force: int = 0


## Seconds since the last event of this kind.
func since(kind: String) -> float:
	return _world.step_index * DT - float(_last.get(SimEventBuffer.Kind[kind], -INF))


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		if parts.size() != 2 or not _args.has(parts[0]):
			printerr("capture_game: unknown argument %s" % arg)
			quit(2)
			return
		_args[parts[0]] = parts[1]
	_read_plans()
	DirAccess.make_dir_recursive_absolute(_args["out"])
	_facts = FileAccess.open(str(_args["out"]).path_join("facts.jsonl"), FileAccess.WRITE)
	if _args["film"] != "":
		_film = _args["film"]
		DirAccess.make_dir_recursive_absolute(_film)
	_app = (load("res://scenes/battle.tscn") as PackedScene).instantiate() as BattleApp
	root.add_child(_app)
	_run.call_deferred()


func _read_plans() -> void:
	for entry in str(_args["do"]).split(";", false):
		var time := entry.get_slice(":", 0)
		var what := entry.substr(time.length() + 1)
		_todo.append([float(time), what.get_slice("=", 0), what.get_slice("=", 1)])
	for entry in str(_args["shots"]).split(";", false):
		var name := entry.get_slice(":", 0)
		var rule := Expression.new()
		if rule.parse(entry.substr(name.length() + 1), ["w", "n", "t", "b", "over"]) != OK:
			printerr("capture_game: %s: %s" % [entry, rule.get_error_text()])
			quit(2)
		_shots[name] = rule


func _run() -> void:
	await process_frame
	var registry := DataRegistry.load_dir()
	var run_seed := int(_args["seed"])
	var config := RunConfig.new(run_seed, RunConfig.Mode.BATTLE, int(_args["extra"]))
	_world = SimWorld.new(config, registry)
	_app._world = _world
	_app._view.bind(_world)
	_app._hud.bind(_world, _app._perf)
	_app._accumulator = 1e-4
	_bot = BotRunner.make_bot(_args["bot"], registry, run_seed)
	_set_picture()
	RenderingServer.render_loop_enabled = false
	var every := int(_args["every"])
	var frame := 0
	var over := 0.0
	while _world.step_index * DT < float(_args["seconds"]) and over < float(_args["tail"]):
		_steer()
		await process_frame
		_note_events()
		var ended: bool = not BotRunner._running(_world)
		over += DT if ended else 0.0
		var wanted := _due_shots(over)
		var filmed := _film != "" and frame % every == 0
		filmed = filmed and _world.step_index * DT >= float(_args["from"])
		if filmed or not wanted.is_empty():
			_draw(filmed, wanted)
		if _film == "" and _shots.is_empty():
			break
		frame += 1
	for name: String in _shots:
		printerr("capture_game: no moment for picture %s" % name)
	print(
		"capture_game: seed %d %s ended %s after %.2f s, hash %d"
		% [run_seed, _args["bot"], ["running", "lost", "boss", "won"][_world.phase],
			_world.step_index * DT, _world.state_hash()]
	)
	quit()


func _set_picture() -> void:
	var view := _app.get_node("BattleView")
	if view.has_method("set_quality"):
		view.call("set_quality", _args["quality"] == "high")
	if _args["msaa"] != "":
		root.msaa_3d = Viewport.MSAA_2X if _args["msaa"] == "2" else Viewport.MSAA_DISABLED
	if _args["camera"] == "original":
		view.get_node("Camera3D").call("set_original", true)
	_app.get_node("DebugOverlay").visible = false
	if _args["hud"] == "0":
		_app.get_node("BattleHud").visible = false


## What the thumb and the debug menu do in the step the coming frame plays.
func _steer() -> void:
	var t := _world.step_index * DT
	while not _todo.is_empty() and t >= float(_todo[0][0]):
		_do(_todo[0][1], _todo[0][2])
		_todo.pop_front()
	if _app._view.in_hitstop() or not BotRunner._running(_world):
		return
	var lateral := 0.0
	match _args["steer"]:
		"bot":
			_bot.decide(_world, _input)
			lateral = _input.lateral
		"sweep":
			# Wall to wall, faster and faster, with stops against the wall.
			var pace := 0.35 + 0.05 * t
			var want := clampf(sin(t * TAU * pace) * 1.5, -1.0, 1.0) * 5.0
			lateral = clampf(want - _world.squad_x, -0.35, 0.35)
	_app._input._pending = lateral


func _do(what: String, value: String) -> void:
	var a := int(value.get_slice("/", 0))
	var b := int(value.get_slice("/", 1)) if "/" in value else 0
	var state: SimState = _world._state
	match what:
		"boss":
			_app._queued_boss = true
		"army":
			_app._queued_army = Vector2i(a, b)
		"attack":
			_app.boss_attack = a
		"phase":
			_app._queued_phase = a
		"rage":
			_app._queue_boss_time(a == 1)
		"gates":
			_app._queued_gate_row = true
		"spawn":
			_app._queued_spawns = a
		"invincible":
			_app.invincible = a == 1
		"tier":
			state.weapon_tier = a
		"add":
			ArmyOps.add_soldiers(state, a, b)
		"kill":
			for i in mini(a, state.soldiers.count):
				state.soldiers.hp[i] = 0.0
		_:
			printerr("capture_game: unknown step %s" % what)


## BattleApp has drained the step's events into its own buffer.
func _note_events() -> void:
	for i in _app._events.count:
		_last[_app._events.kind[i]] = _world.step_index * DT


func _due_shots(over: float) -> PackedStringArray:
	var out := PackedStringArray()
	var inputs := [_world, _world.soldier_count, _world.step_index * DT, _world.boss, over]
	for name: String in _shots:
		if (_shots[name] as Expression).execute(inputs, self) == true:
			out.append(name)
	for name in out:
		_shots.erase(name)
	return out


func _draw(filmed: bool, wanted: PackedStringArray) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	for name in wanted:
		image.save_png(str(_args["out"]).path_join(name + ".png"))
	if filmed:
		_filmed += 1
		image.save_jpg(_film.path_join("%05d.jpg" % _filmed), 0.95)
	var fact := {
		"t": snappedf(_world.step_index * DT, 0.001), "n": _world.soldier_count,
		"reserve": _world.reserve_count, "boss": _world.boss.active, "shots": wanted,
	}
	_facts.store_line(JSON.stringify(fact))
