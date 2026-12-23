extends RefCounted
## The situations the prototype is judged in, as timelines that play the same every time: which
## soldiers join or fall when, where the player holds the squad, what the boss does. The preview
## and the tests both call advance() once a frame. Numbers of gates and boss attacks come from
## data/*.json, so a warning lasts as long and takes as many soldiers as in the game.

## What an event does. The boss and gate ones are also handed to the caller as cues.
enum Do {
	ADD, FRONT, SCATTER, RESERVE, GATE, GATE_PASSED, WARN_CHARGE, CHARGE, WARN_JUMP, LEAP, LAND
}

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const IDS: Array[StringName] = [
	&"grow_1_10",
	&"grow_10_30",
	&"grow_30_100",
	&"grow_100_300",
	&"losses_300_200",
	&"losses_200_30",
	&"refills",
	&"slides",
	&"wall_left",
	&"wall_right",
	&"volley",
	&"boss_charge",
	&"boss_jump",
	&"gate",
]
const TITLES := {
	&"grow_1_10": "擴編 1 → 10",
	&"grow_10_30": "擴編 10 → 30",
	&"grow_30_100": "擴編 30 → 100",
	&"grow_100_300": "擴編 100 → 300",
	&"losses_300_200": "持續陣亡 300 → 200",
	&"losses_200_30": "快速陣亡 200 → 30",
	&"refills": "連續補兵",
	&"slides": "快速左右移動",
	&"wall_left": "壓左牆",
	&"wall_right": "壓右牆",
	&"volley": "齊射",
	&"boss_charge": "Boss 衝撞",
	&"boss_jump": "Boss 跳躍",
	&"gate": "通過數字門",
}
## Out of reach, so the squad ends up pressed against the wall.
const WALL := 9.0
## Metres before the army a gate row starts in "gate": seen from here it is read in full.
const GATE_FROM_Z := -25.0
const GATE_GAIN := 40
const GATE_LOSS := -20

var id: StringName
var title: String
## The whole length, and soldiers standing at its start.
var seconds: float = 6.0
var start_count: int = 100
## Whether the army runs (the ground moves by) and shoots.
var running: bool = true
var shooting: bool = true
## Everybody shoots at the same moment, whatever the switch in the menu says.
var volley: bool = false
var time: float = 0.0

var _events: Array[Dictionary] = []
## (from this second on, hold the squad here)
var _path := PackedVector2Array()
var _next: int = 0
var _registry: DataRegistry
var _boss: BossDef
## Where the attack under way was aimed when its warning began.
var _aim_x: float = 0.0


func _init(which: StringName) -> void:
	id = which
	title = TITLES[which]
	_registry = DataRegistry.load_dir()
	_boss = _registry.bosses[_registry.levels[0].boss]
	match which:
		&"grow_1_10", &"grow_10_30", &"grow_30_100", &"grow_100_300":
			_write_growth()
		&"losses_300_200", &"losses_200_30", &"refills":
			_write_losses()
		&"slides", &"wall_left", &"wall_right", &"volley":
			_write_moves()
		&"boss_charge", &"boss_jump":
			_write_boss()
		&"gate":
			_write_gate()
	_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["at"] < b["at"])


## Puts the army and the timeline back to the start. `count` above 0 replaces the start size, to
## see walls, shots and boss attacks with another army.
func begin(army: Army, count: int = 0) -> void:
	time = 0.0
	_next = 0
	army.reset(count if count > 0 else start_count)
	army.real.firing = shooting
	army.ground_speed = _registry.battle.scroll_speed if running else 0.0


func finished() -> bool:
	return time >= seconds


## Plays delta seconds of the timeline and of the army. Returns the gate and boss events that
## began now; what each holds is written where it is made.
func advance(army: Army, delta: float) -> Array[Dictionary]:
	var cues: Array[Dictionary] = []
	time += delta
	while _next < _events.size() and _events[_next]["at"] <= time:
		_play(army, _events[_next], cues)
		_next += 1
	for key in _path:
		if key.x <= time:
			army.target_x = key.y
	army.advance(delta)
	return cues


func _write_growth() -> void:
	seconds = 5.0
	match id:
		&"grow_1_10":
			start_count = 1
			for k in 9:
				_at(0.5 + k * 0.35, Do.ADD, 1)
		&"grow_10_30":
			start_count = 10
			_at(0.8, Do.ADD, 5)
			_at(2.0, Do.ADD, 5)
			_at(3.2, Do.ADD, 10)
		&"grow_30_100":
			start_count = 30
			_at(0.8, Do.ADD, 10)
			_at(2.0, Do.ADD, 20)
			_at(3.2, Do.ADD, 40)
		&"grow_100_300":
			start_count = 100
			_at(0.8, Do.ADD, 50)
			_at(2.6, Do.ADD, 150)


func _write_losses() -> void:
	match id:
		&"losses_300_200":
			start_count = 300
			seconds = 11.0
			# Mostly at the front, where enemies arrive, some anywhere (barrels, spikes).
			for k in 100:
				_at(0.5 + k * 0.09, Do.SCATTER if k % 4 == 3 else Do.FRONT, 1)
		&"losses_200_30":
			start_count = 200
			seconds = 5.0
			for k in 34:
				_at(0.5 + k * 0.07, Do.SCATTER if k % 3 == 2 else Do.FRONT, 5)
		&"refills":
			start_count = 100
			seconds = 11.0
			# First as on the run: the reserve fills every place at once. Then as in the boss
			# fight: a blow, a wait, and a trickle from the rear.
			_at(0.0, Do.RESERVE, 60)
			for k in 60:
				_at(0.5 + k * 0.07, Do.SCATTER if k % 2 == 1 else Do.FRONT, 1)
			_at(5.0, Do.SCATTER, 30)
			var battle := _registry.battle
			for k in 30:
				_at(5.0 + battle.boss_refill_wait + k / battle.boss_refill_rate, Do.ADD, 1)


func _write_moves() -> void:
	match id:
		&"slides":
			start_count = 150
			seconds = 7.0
			for k in 5:
				_path.append(Vector2(0.4 + k * 1.1, WALL if k % 2 == 0 else -WALL))
			_path.append(Vector2(5.9, 0.0))
		&"wall_left", &"wall_right":
			start_count = 300
			seconds = 7.0
			var side := -1.0 if id == &"wall_left" else 1.0
			_path = [Vector2(0.4, WALL * side), Vector2(5.5, 0.0)]
			# The army shrinks at the wall, so the squeeze loosens while it is pressed.
			for k in 40:
				_at(2.5 + k * 0.05, Do.SCATTER, 1)
		&"volley":
			start_count = 100
			seconds = 5.0
			running = false
			volley = true


func _write_boss() -> void:
	start_count = 200
	seconds = 7.0
	running = false
	if id == &"boss_charge":
		var warned := 1.0
		_at(warned, Do.WARN_CHARGE, 0)
		# It starts near_gap metres before the front line and hits when it gets there.
		var hits := warned + _boss.telegraph[0] + _boss.near_gap / _boss.charge_speed[0]
		_at(warned + _boss.telegraph[0], Do.CHARGE, 0)
		_at(hits, Do.LAND, 0)
		return
	_at(1.0, Do.WARN_JUMP, 0)
	_at(1.0 + _boss.jump_telegraph[0], Do.LEAP, 0)
	_at(1.0 + _boss.jump_telegraph[0] + _boss.jump_airtime[0], Do.LAND, 1)
	# The player moves too late, so the circle catches the army's side.
	_path = [Vector2(1.0 + _boss.jump_telegraph[0], 1.5)]


func _write_gate() -> void:
	start_count = 60
	var arrives := 0.5 - GATE_FROM_Z / _registry.battle.scroll_speed
	seconds = arrives + 2.5
	_at(0.5, Do.GATE, 0)
	_at(arrives, Do.GATE_PASSED, GATE_GAIN)
	_path = [Vector2(2.0, _registry.battle.lane_width * 0.25)]


func _at(second: float, what: Do, n: int) -> void:
	_events.append({"at": second, "do": what, "n": n})


func _play(army: Army, event: Dictionary, cues: Array[Dictionary]) -> void:
	var n: int = event["n"]
	match event["do"]:
		Do.ADD:
			army.add(n)
		Do.RESERVE:
			army.set_reserve(n)
		Do.FRONT:
			army.real.pick_front(n)
			army.bury()
		Do.SCATTER:
			army.real.pick_scattered(n)
			army.bury()
		Do.GATE:
			var cue := {"do": Do.GATE, "z": GATE_FROM_Z, "speed": _registry.battle.scroll_speed}
			cue["left"] = GATE_LOSS
			cue["right"] = GATE_GAIN
			cues.append(cue)
		Do.GATE_PASSED:
			army.add(n)
			cues.append({"do": Do.GATE_PASSED, "gain": n})
		_:
			cues.append(_play_boss(army, event["do"], n == 1))


## The boss's numbers are those of its first phase.
func _play_boss(army: Army, what: Do, jump: bool) -> Dictionary:
	var half := _registry.battle.lane_width * 0.5
	var start_z := -_boss.near_gap - _boss.depth * 0.5
	match what:
		Do.WARN_CHARGE:
			var limit := maxf(half - maxf(_boss.width, _boss.strip_width[0]) * 0.5, 0.0)
			_aim_x = clampf(army.frame.squad_x, -limit, limit)
			return _cue(what, start_z, _boss.strip_width[0], _boss.telegraph[0])
		Do.CHARGE:
			var run := (_boss.charge_end_z - start_z) / _boss.charge_speed[0]
			return _cue(what, _boss.charge_end_z, _boss.strip_width[0], run)
		Do.WARN_JUMP:
			var limit := half - _boss.width * 0.5
			_aim_x = clampf(army.frame.squad_x, -limit, limit)
			return _cue(what, _boss.jump_reach, _boss.jump_radius[0], _boss.jump_telegraph[0])
		Do.LEAP:
			return _cue(what, _boss.jump_reach, _boss.jump_radius[0], _boss.jump_airtime[0])
	var fell := 0
	var middle := Vector2(_aim_x, _boss.jump_reach if jump else 0.0)
	if jump:
		var ratio := _boss.jump_hit_ratio[0]
		fell = army.real.pick_circle(middle.x, middle.y, _boss.jump_radius[0], ratio)
	else:
		fell = army.real.pick_strip(_aim_x, _boss.strip_width[0], _boss.hit_ratio[0])
	army.bury(Army.Blow.new(middle, jump))
	var cue := _cue(what, middle.y, 0.0, 0.0)
	cue["fell"] = fell
	return cue


## x: the strip's or the circle's middle. z: where the boss waits (WARN_CHARGE) or runs to (CHARGE),
## or the circle's middle. size: the strip's width or the circle's radius. seconds: how long it
## lasts. LAND also says how many soldiers fell.
func _cue(what: Do, z: float, size: float, lasts: float) -> Dictionary:
	return {"do": what, "x": _aim_x, "z": z, "size": size, "seconds": lasts}
