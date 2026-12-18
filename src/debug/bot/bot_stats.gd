class_name BotStats
extends RefCounted
## What a bot run did beyond winning or losing (D24, TEST_PLAN.md section 4): the shape of the
## run's encounter schedule, how the gates it passed had been shot up, the rewards it collected
## and how the boss fight went. BotRunner feeds it every step; result() adds its figures.

const GATE := EncounterSchedule.Kind.GATE
## Kinds of the first entries of the schedule, as a string: compared across seeds for variety.
const LAYOUT_ENTRIES := 16

var _start_value := {}
var _pre_row := PackedInt32Array()
var _pre_x0 := PackedFloat32Array()
var _pre_x1 := PackedFloat32Array()
var _pre_z := PackedFloat32Array()
var _pre_levels := PackedInt32Array()
var _pre_top := PackedFloat32Array()
var _passed := 0
var _growth_passed := 0
var _negative_growth := 0
var _flipped := 0
var _filled := 0
var _sealed_missed := 0
var _by_effect := {}
var _rewards := 0
var _boss_spawn_step := -1
var _boss_end_step := -1


## Remembers each gate's value when first seen, and the gates in flight before the step.
func before_step(world: SimWorld) -> void:
	_pre_row = world.gate_row
	_pre_x0 = world.gate_x_min
	_pre_x1 = world.gate_x_max
	_pre_z = world.gate_z
	_pre_levels = world.gate_levels
	_pre_top = world.gate_top_value
	var values := world.gate_value
	for i in _pre_row.size():
		var key := Vector2(_pre_row[i], _pre_x0[i])
		if not _start_value.has(key):
			_start_value[key] = values[i]


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	for e in events.count:
		match events.kind[e]:
			SimEventBuffer.Kind.GATE_PASSED:
				_count_gate(events.x[e], events.value[e], events.ival[e])
			SimEventBuffer.Kind.GATE_SEALED_PASSED:
				_sealed_missed += 1
			SimEventBuffer.Kind.CRATE_BROKEN:
				_rewards += 1 if events.ival[e] != CrateReward.Kind.NONE else 0
			SimEventBuffer.Kind.BOSS_SPAWNED:
				_boss_spawn_step = world.step_index
	if _boss_spawn_step >= 0 and _boss_end_step < 0 and not world.boss.active:
		_boss_end_step = world.step_index
	if _boss_spawn_step >= 0 and _boss_end_step < 0 and world.boss.hp <= 0.0:
		_boss_end_step = world.step_index


## Rows in flight reuse the same gate centres, so the passed gate is the one at the event's centre
## nearest the squad (largest z): the row being passed, not a later one.
func _count_gate(centre: float, value: float, effect: int) -> void:
	_passed += 1
	_by_effect[effect] = int(_by_effect.get(effect, 0)) + 1
	var i := -1
	for j in _pre_row.size():
		if (
			absf((_pre_x0[j] + _pre_x1[j]) * 0.5 - centre) <= 1e-3
			and (i < 0 or _pre_z[j] > _pre_z[i])
		):
			i = j
	if i < 0 or _pre_levels[i] <= 1:
		return
	_growth_passed += 1
	var start: float = _start_value.get(Vector2(_pre_row[i], _pre_x0[i]), value)
	if start < 0.0:
		_negative_growth += 1
		_flipped += 1 if value > 0.0 else 0
	_filled += 1 if value >= _pre_top[i] - 1e-3 else 0


## Adds this run's figures to a BotRunner result.
func add_to(result: Dictionary, world: SimWorld) -> void:
	_add_schedule(result, world.schedule_times, world.schedule_kinds)
	result["gates_passed"] = _passed
	result["growth_passed"] = _growth_passed
	result["negative_growth_passed"] = _negative_growth
	result["negative_flipped"] = _flipped
	result["growth_filled"] = _filled
	result["sealed_missed"] = _sealed_missed
	var effects := {}
	for effect: int in _by_effect:
		effects[GateEffect.Kind.keys()[effect]] = _by_effect[effect]
	result["passed_by_effect"] = effects
	result["rewards"] = _rewards
	result["end_soldiers"] = world.soldier_total
	result["boss_attacks"] = world.boss.attacks if _boss_spawn_step >= 0 else -1
	var end := _boss_end_step if _boss_end_step >= 0 else world.step_index
	result["boss_seconds"] = (
		snappedf((end - _boss_spawn_step) * SimWorld.DT, 0.01) if _boss_spawn_step >= 0 else -1.0
	)


static func _add_schedule(
	result: Dictionary, times: PackedFloat32Array, kinds: PackedInt32Array
) -> void:
	var gate_gaps := PackedFloat32Array()
	var event_gaps := PackedFloat32Array()
	var last_gate := NAN
	var layout := ""
	for i in times.size():
		if i > 0:
			event_gaps.append(times[i] - times[i - 1])
		if kinds[i] == GATE:
			if not is_nan(last_gate):
				gate_gaps.append(times[i] - last_gate)
			last_gate = times[i]
		if i < LAYOUT_ENTRIES:
			layout += "GBS"[kinds[i]]
	result["gate_rows"] = kinds.count(GATE)
	result["barrel_rows"] = kinds.count(EncounterSchedule.Kind.BARREL)
	result["spike_traps"] = kinds.count(EncounterSchedule.Kind.SPIKE)
	result["gate_gaps"] = Array(gate_gaps).map(func(v: float) -> float: return snappedf(v, 0.01))
	result["event_gaps"] = Array(event_gaps).map(func(v: float) -> float: return snappedf(v, 0.01))
	result["layout"] = layout
