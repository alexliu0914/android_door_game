class_name ThreatStats
extends RefCounted
## How much the boss fight threatened the army (P4-A5, TEST_PLAN.md section 4): each landed attack
## with the army and the boss before and after it, how low the field went, when it first emptied,
## and what the emergency reinforcement (BossRefill) did. Reads only SimWorld's readouts and events.

## Field sizes whose seconds below are counted.
const LOW_FIELDS: PackedInt32Array = [10, 30, 60]

var _hit_kinds := PackedInt32Array()
var _spawned := false
var _start := []
var _b_field := 0
var _b_reserve := 0
var _b_power := 0.0
var _b_hp := 0.0
var _log := []
var _min_field := 1 << 30
var _min_power := INF
var _deaths := 0
var _steps := 0
var _enrage_steps := 0
var _full_steps := 0
## [fight s, reserve then, boss hp] when the field first emptied; [fight s, size, reserve after,
## boss hp, enrage level] at the reinforcement.
var _first_zero := []
var _rescue := []
var _rescue_next := -1.0
var _zero_again := false
var _low := PackedInt32Array([0, 0, 0])


func _init() -> void:
	var k := SimEventBuffer.Kind
	_hit_kinds = [k.BOSS_CHARGE_HIT, k.BOSS_JUMP_LANDED, k.BOSS_SMASH_LANDED]


func before_step(world: SimWorld) -> void:
	_b_field = world.soldier_count
	_b_reserve = world.reserve_count
	_b_power = world.lasting_power
	_b_hp = world.boss.hp


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	var rescued := false
	for e in events.count:
		var kind := events.kind[e]
		if kind == SimEventBuffer.Kind.BOSS_SPAWNED:
			_spawned = true
			_start = [world.soldier_count, world.reserve_count, roundi(world.lasting_power)]
		if not _spawned:
			continue
		if kind == SimEventBuffer.Kind.SOLDIER_KILLED:
			_deaths += 1
		rescued = rescued or kind == SimEventBuffer.Kind.BOSS_RESCUE
		var hit := _hit_kinds.find(kind)
		if hit >= 0:
			_attack(world, hit, events.ival[e], int(events.value[e]))
	if not _spawned:
		return
	_empty_field(world, rescued)
	if not world.boss.active and world.phase != SimWorld.Phase.LOST:
		return
	_steps += 1
	for k in LOW_FIELDS.size():
		_low[k] += 1 if world.soldier_count < LOW_FIELDS[k] else 0
	_min_field = mini(_min_field, world.soldier_count)
	_min_power = minf(_min_power, world.lasting_power)
	_enrage_steps += 1 if world.boss.enrage_level > 0.0 else 0
	_full_steps += 1 if world.boss.enrage_level >= 1.0 else 0


## One landed attack: [level s, fight s, kind, phase, knocked, boss hp, field and reserve before,
## field and reserve after, lasting power before and after, hit ratio, enrage level].
func _attack(world: SimWorld, kind: int, phase: int, knocked: int) -> void:
	var boss := world.boss
	if not _rescue.is_empty() and _rescue_next < 0.0:
		_rescue_next = snappedf(boss.fight_seconds - _rescue[0], 0.01)
	(
		_log
		. append(
			[
				snappedf(world.step_index * SimWorld.DT, 0.01),
				snappedf(boss.fight_seconds, 0.01),
				kind,
				phase,
				knocked,
				roundi(_b_hp),
				_b_field,
				_b_reserve,
				world.soldier_count,
				world.reserve_count,
				roundi(_b_power),
				roundi(world.lasting_power),
				snappedf(boss.attack_hit_ratio, 0.001),
				snappedf(boss.enrage_level, 0.01),
			]
		)
	)


## The field emptied this step if the reinforcement came or the fight was lost.
func _empty_field(world: SimWorld, rescued: bool) -> void:
	var lost := world.phase == SimWorld.Phase.LOST and world.soldier_count == 0
	if not rescued and not (lost and _steps > 0 and world.step_index > 0):
		return
	if lost and _zero_again:
		return
	var now := snappedf((_steps + 1) * SimWorld.DT, 0.01)
	var boss := world.boss
	if _first_zero.is_empty():
		var reserve := world.reserve_count + (boss.rescue_size if rescued else 0)
		_first_zero = [now, reserve, roundi(_b_hp)]
	if rescued:
		_rescue = [
			now,
			boss.rescue_size,
			world.reserve_count,
			roundi(_b_hp),
			snappedf(boss.enrage_level, 0.01)
		]
	elif not _rescue.is_empty():
		_zero_again = true


func add_to(result: Dictionary, world: SimWorld) -> void:
	if not _spawned:
		return
	result["t_start"] = _start
	result["t_end"] = [world.soldier_count, world.reserve_count, roundi(world.lasting_power)]
	result["t_log"] = _log
	result["t_min_field"] = _min_field if _steps > 0 else _start[0]
	result["t_min_power"] = roundi(_min_power) if _steps > 0 else _start[2]
	result["t_deaths"] = _deaths
	result["t_fight_s"] = snappedf(_steps * SimWorld.DT, 0.01)
	result["t_enrage_s"] = snappedf(_enrage_steps * SimWorld.DT, 0.01)
	result["t_full_enrage_s"] = snappedf(_full_steps * SimWorld.DT, 0.01)
	result["t_boss_max_hp"] = roundi(world.boss.max_hp)
	result["t_first_zero"] = _first_zero
	result["t_rescue"] = _rescue
	result["t_rescue_next"] = _rescue_next
	result["t_zero_again"] = _zero_again
	var low := []
	for steps in _low:
		low.append(snappedf(steps * SimWorld.DT, 0.01))
	result["t_low_s"] = low
	result["front_wiped"] = world.boss.front_wiped
