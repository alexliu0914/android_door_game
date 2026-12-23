extends RefCounted
## Plays the cues of r5_scenarios.gd on a lane: the gate row rolling up, the boss walking in,
## warning, charging or leaping, and going home. Also the busy scene of the performance test: the
## boss threatening without end, robots and a gate, with the same load every time and no losses.
## Numbers are the boss's own (data/bosses.json) through the cues.

enum Act { NONE, STAND, WARN_CHARGE, CHARGE, WARN_JUMP, JUMP, RECOVER, HOME, LEAVE }

const Scenarios := preload("res://prototypes/infantry/r5/r5_scenarios.gd")
const Lane := preload("res://prototypes/infantry/r5/r5_lane_base.gd")

## Seconds the boss of "boss_charge" has to walk up before its warning (r5_scenarios.gd).
const WALK_IN := 1.0
const GATE_GONE_Z := 1.0
## Share of his recovery a boss stands still where he struck before he steps back.
const STANDS_SHARE := 0.1
## The busy scene: one round of a charge and a jump, and what stands on the road.
const ROUND := 7.0
const CHARGE_AT := 1.0
const JUMP_AT := 4.2
const ROBOTS := 6
const ROW_FROM_Z := -38.0
## Where a boss that is done walks out of sight.
const GONE_Z := -90.0

## False leaves the ground free of warnings and strike flashes.
var warnings_on: bool = true:
	set(on):
		warnings_on = on
		if not on and _lane != null:
			# The steps below only stop renewing them, so one under way would stay.
			_lane.warn_charge(_aim_x, _size, -1.0)
			_lane.warn_circle(_aim_x, _boss.jump_reach, _size, -1.0)
var busy: bool = false

var _lane: Lane
var _boss: BossDef
var _act: Act = Act.NONE
var _time: float = 0.0
var _seconds: float = 1.0
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _at := Vector3.ZERO
var _aim_x: float = 0.0
var _size: float = 0.0
var _gate: Dictionary = {}
var _gate_z: float = 0.0
var _round: float = 0.0
var _row: float = 0.0
var _robot_x := PackedFloat32Array()
var _robot_z := PackedFloat32Array()


## What is under way goes on here: advance() puts it on the new road.
func set_lane(lane: Lane) -> void:
	if _lane != null:
		_lane.clear()
	_lane = lane
	_boss = lane.registry.bosses[lane.registry.levels[0].boss]


func clear() -> void:
	busy = false
	_act = Act.NONE
	_gate = {}
	_lane.clear()


## Something of a scenario is still on the road.
func is_playing() -> bool:
	return _act != Act.NONE or not _gate.is_empty()


## A boss scenario starts: the boss stands at home, or walks up for a charge.
func enter_boss(charges: bool) -> void:
	_at = _home()
	_go(Act.STAND, WALK_IN, Vector3(0.0, 0.0, _near_z()) if charges else _home())


func start_busy() -> void:
	clear()
	busy = true
	# Its attacks go down the middle, wherever the last scenario aimed.
	_aim_x = 0.0
	_round = 0.0
	_row = ROW_FROM_Z
	_robot_x.resize(ROBOTS)
	_robot_z.resize(ROBOTS)
	enter_boss(true)


func take(cues: Array[Dictionary]) -> void:
	for cue in cues:
		_take(cue)


func advance(delta: float) -> void:
	if busy:
		_advance_busy(delta)
	if not _gate.is_empty():
		_gate_z += float(_gate["speed"]) * delta
		if _gate_z > GATE_GONE_Z:
			_gate = {}
			_lane.hide_gate()
		else:
			_lane.show_gate(_gate_z, _gate["left"], _gate["right"])
	if _act != Act.NONE:
		_advance_boss(delta)


func _take(cue: Dictionary) -> void:
	match cue["do"]:
		Scenarios.Do.GATE:
			_gate = cue
			_gate_z = cue["z"]
		Scenarios.Do.WARN_CHARGE:
			_aim(cue)
			_go(Act.WARN_CHARGE, cue["seconds"], Vector3(cue["x"], 0.0, cue["z"]))
		Scenarios.Do.CHARGE:
			_go(Act.CHARGE, cue["seconds"], Vector3(cue["x"], 0.0, cue["z"]))
		Scenarios.Do.WARN_JUMP:
			_aim(cue)
			_go(Act.WARN_JUMP, cue["seconds"], _at)
		Scenarios.Do.LEAP:
			_go(Act.JUMP, cue["seconds"], Vector3(cue["x"], 0.0, cue["z"]))
		Scenarios.Do.LAND:
			_strike(cue["z"])


func _aim(cue: Dictionary) -> void:
	_aim_x = cue["x"]
	_size = cue["size"]


func _go(act: Act, seconds: float, to: Vector3) -> void:
	_act = act
	_time = 0.0
	_seconds = maxf(seconds, 0.01)
	_from = _at
	_to = to


func _strike(z: float) -> void:
	var jumped := _act == Act.JUMP
	_lane.warn_charge(_aim_x, _size, -1.0)
	_lane.warn_circle(_aim_x, z, _size, -1.0)
	if warnings_on and jumped:
		_lane.strike_circle(_aim_x, z, _size)
	elif warnings_on:
		_lane.strike_charge(_aim_x, _size)
	if jumped:
		_at = _to
		_go(Act.RECOVER, _boss.jump_recover[0], _before_army())


func _advance_boss(delta: float) -> void:
	_time += delta
	var part := minf(_time / _seconds, 1.0)
	var acts := Lane.Warnings.Act
	var pose := acts.IDLE
	match _act:
		Act.STAND, Act.HOME, Act.LEAVE:
			_at = _from.lerp(_to, part)
			pose = acts.WALK if part < 1.0 and _from != _to else acts.IDLE
		Act.WARN_CHARGE:
			# The warning starts where the boss will charge from; it steps there in a moment.
			_at = _from.lerp(_to, minf(_time * 6.0, 1.0))
			pose = acts.CHARGE_WARN
		Act.CHARGE:
			_at = _from.lerp(_to, part)
			pose = acts.CHARGE
		Act.WARN_JUMP:
			pose = acts.JUMP_WARN
		Act.JUMP:
			_at = _from.lerp(_to, part)
			pose = acts.JUMP
		Act.RECOVER:
			# In the game he stands among the soldiers for as long. Here he steps back out of them
			# meanwhile, so what he struck down is seen and nobody closes up through him.
			_at = _from.lerp(_to, smoothstep(STANDS_SHARE, 1.0, part))
			pose = acts.RECOVER
	_lane.show_boss(_at, _lane.boss_pose(pose, part))
	if warnings_on and _act == Act.WARN_CHARGE:
		_lane.warn_charge(_aim_x, _size, part)
	elif warnings_on and (_act == Act.WARN_JUMP or _act == Act.JUMP):
		var shown := part if _act == Act.WARN_JUMP else 1.0
		_lane.warn_circle(_aim_x, _boss.jump_reach, _size, shown)
	if part >= 1.0:
		_next_act()


func _next_act() -> void:
	match _act:
		Act.CHARGE:
			_lane.warn_charge(_aim_x, _size, -1.0)
			_go(Act.RECOVER, _boss.recover[0], _before_army())
		Act.JUMP:
			# In a scenario the landing is a cue of its own, with the soldiers it hits.
			if busy:
				_strike(_boss.jump_reach)
		Act.RECOVER:
			_go(Act.HOME, _at.distance_to(_home()) / _boss.return_speed, _home())
		Act.HOME:
			if busy:
				_go(Act.STAND, 0.5, _home())
			else:
				var out := Vector3(0.0, 0.0, GONE_Z)
				_go(Act.LEAVE, _at.distance_to(out) / _boss.enter_speed, out)
		Act.LEAVE:
			_act = Act.NONE
			_lane.hide_boss()


## Charge and jump by turns with the scenario's own lengths, and a row of robots and a gate that
## rolls up again and again.
func _advance_busy(delta: float) -> void:
	var before := _round
	_round = fposmod(_round + delta, ROUND)
	var run := (_boss.charge_end_z - _near_z()) / _boss.charge_speed[0]
	var warned := _boss.telegraph[0]
	var jump_warned := _boss.jump_telegraph[0]
	if _passed(before, CHARGE_AT):
		_size = _boss.strip_width[0]
		_go(Act.WARN_CHARGE, warned, Vector3(0.0, 0.0, _near_z()))
	elif _passed(before, CHARGE_AT + warned):
		_go(Act.CHARGE, run, Vector3(0.0, 0.0, _boss.charge_end_z))
	elif _passed(before, CHARGE_AT + warned + _boss.near_gap / _boss.charge_speed[0]):
		_strike(0.0)
	elif _passed(before, JUMP_AT):
		_size = _boss.jump_radius[0]
		_go(Act.WARN_JUMP, jump_warned, _at)
	elif _passed(before, JUMP_AT + jump_warned):
		_go(Act.JUMP, _boss.jump_airtime[0], Vector3(0.0, 0.0, _boss.jump_reach))
	_row += _lane.battle.scroll_speed * delta
	if _row > GATE_GONE_Z:
		_row = ROW_FROM_Z
	_lane.show_gate(_row, Scenarios.GATE_LOSS, Scenarios.GATE_GAIN)
	for i in ROBOTS:
		_robot_x[i] = (i - (ROBOTS - 1) * 0.5) * 1.3
		_robot_z[i] = _row - 4.0 - (i % 2)
	_lane.show_enemies(_robot_x, _robot_z)


func _passed(before: float, second: float) -> bool:
	return before < second and _round >= second


func _home() -> Vector3:
	return Vector3(0.0, 0.0, _boss.home_z)


## As near to the army as he stands without touching it, at the place of his attack.
func _before_army() -> Vector3:
	return Vector3(_at.x, 0.0, _near_z())


## Where the boss starts a charge: its front near_gap before the army.
func _near_z() -> float:
	return -_boss.near_gap - _boss.depth * 0.5
