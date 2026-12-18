class_name AimStats
extends RefCounted
## Where a bot's boss-fight fire went (P4-A3, TEST_PLAN.md section 4, GAME_BALANCE.md 16). Every
## volley fired while the boss can be hit counts its damage as launched; the boss's hit points
## lost count as landed. Both are split by what the boss was doing (BossSim.State) and by whether
## it stood in front of the squad (|boss x - squad x| <= half its width) or off to the side. A
## volley also counts as geometrically on target when a pellet's line, at the moment it was fired,
## crosses the boss's width at the boss's depth within range: that is not a hit (the boss moves,
## other bullets get there first), so it is reported next to the real figure, never instead of it.
## Reads only SimWorld's readouts and events.

const STATES := 6

var _units: Array[UnitDef] = []
var _weapon_damage := PackedFloat32Array()
## Per pellet of each unit type: its drift in the fan.
var _pellets: Array[PackedFloat32Array] = []
var _last_hp: float = -1.0
## The boss's state and side in the last step it was on the field.
var _last_state: int = 0
var _last_side: int = 0
## [state] and [0 centred, 1 off to the side]: damage launched and damage landed.
var _launched := PackedFloat64Array()
var _landed := PackedFloat64Array()
var _side_launched := PackedFloat64Array([0.0, 0.0])
var _side_landed := PackedFloat64Array([0.0, 0.0])
var _side_steps := PackedInt32Array([0, 0])
var _on_target: float = 0.0
## Damage the army could have fired: its power (damage x shots x rate) over the fight.
var _power_seconds: float = 0.0


func _init(registry: DataRegistry) -> void:
	_units = registry.units
	_weapon_damage = registry.battle.weapon_damage
	for def in _units:
		var drifts := PackedFloat32Array()
		for k in def.shots:
			var spread := def.spread_deg if def.shots > 1 else 0.0
			var angle := (
				-spread * 0.5 + (k * spread / float(def.shots - 1) if def.shots > 1 else 0.0)
			)
			drifts.append(tan(deg_to_rad(angle)))
		_pellets.append(drifts)
	_launched.resize(STATES)
	_landed.resize(STATES)


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	var boss := world.boss
	# The boss leaves the field in the very step it dies. That step still counts in full (its
	# hits are the killing blow, and its volleys were fired at a living boss), against what the
	# boss was doing the step before.
	var killing := not boss.active and _last_hp > 0.0
	if not boss.active and not killing:
		_last_hp = -1.0
		return
	var side := _last_side
	var state := _last_state
	if not killing:
		side = 0 if absf(boss.x - world.squad_x) <= boss.width * 0.5 else 1
		state = clampi(boss.state, 0, STATES - 1)
	if _last_hp >= 0.0:
		_add_landed(maxf(_last_hp - (0.0 if killing else boss.hp), 0.0), state, side)
	if killing:
		_last_hp = -1.0
	else:
		_last_hp = boss.hp
		_last_state = state
		_last_side = side
		if boss.hp <= 0.0:
			return
	_side_steps[side] += 1
	_power_seconds += world.power * SimWorld.DT
	_count_shots(world, events, state, side)


## The step's volleys: damage launched, and the share whose lines meet the boss.
func _count_shots(world: SimWorld, events: SimEventBuffer, state: int, side: int) -> void:
	var boss := world.boss
	var factor := _weapon_damage[world.weapon_tier] * (1.0 + world.atk_bonus + world.buff_atk)
	for e in events.count:
		if events.kind[e] != SimEventBuffer.Kind.SHOT_FIRED:
			continue
		var type := events.ival[e]
		var def := _units[type]
		var damage := def.damage * factor * def.shots
		_launched[state] += damage
		_side_launched[side] += damage
		var reach := def.attack_range * (1.0 + world.range_bonus)
		var aim := events.value[e]
		var share := 0.0
		for pellet in _pellets[type]:
			var d := BossAim.turn(aim, pellet)
			if _crosses(events.x[e], events.z[e], d, boss, reach):
				share += 1.0
		_on_target += damage * share / float(def.shots)


func _add_landed(lost: float, state: int, side: int) -> void:
	_landed[state] += lost
	_side_landed[side] += lost


## Whether a line from (x, z) drifting d meets the boss's width at its front within reach.
static func _crosses(x: float, z: float, d: float, boss: BossReadout, reach: float) -> bool:
	var front := boss.z + boss.depth * 0.5
	var ahead := z - front
	if ahead < 0.0 or ahead > reach:
		return false
	return absf(x + d * ahead - boss.x) <= boss.width * 0.5


func add_to(result: Dictionary) -> void:
	var launched := 0.0
	for v in _launched:
		launched += v
	if launched <= 0.0:
		return
	result["aim_launched"] = snappedf(launched, 0.1)
	result["aim_on_target"] = snappedf(_on_target, 0.1)
	result["aim_power_s"] = snappedf(_power_seconds, 0.1)
	result["aim_by_state"] = {
		"launched": Array(_launched).map(func(v: float) -> float: return snappedf(v, 0.1)),
		"landed": Array(_landed).map(func(v: float) -> float: return snappedf(v, 0.1)),
	}
	result["aim_by_side"] = {
		"launched": Array(_side_launched).map(func(v: float) -> float: return snappedf(v, 0.1)),
		"landed": Array(_side_landed).map(func(v: float) -> float: return snappedf(v, 0.1)),
		"seconds":
		Array(_side_steps).map(func(n: int) -> float: return snappedf(n * SimWorld.DT, 0.01)),
	}
