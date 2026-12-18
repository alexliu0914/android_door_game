class_name BossStats
extends RefCounted
## How a bot's boss fight went, attack by attack (P4-A, TEST_PLAN.md section 4): which attacks
## came, how many soldiers each took, how many it would have taken had the squad stood where it
## was when the warning appeared, how close the boss came between attacks, how far it moved
## sideways on its own and how long each phase lasted. Reads only what a player sees (SimWorld's
## readouts and events), so it works on any boss version; kinds missing from an older
## SimEventBuffer are simply never counted. P4-A2 adds the smash, the attacks drawn in each phase,
## how often the smash could have come, the dodge feedback and the time spent close to the army.

const KINDS: PackedStringArray = ["charge", "jump", "smash"]
## "Close" for the dwell figure: within this much of near_gap.
const CLOSE_MARGIN := 0.5
## An attack's warning event, and the event that ends it with the soldiers it took.
var _warn_kind := PackedInt32Array()
var _hit_kind := PackedInt32Array()
var _cancel_kind: int = -1
var _unit_radius: float = 0.0

var _spawned := false
var _steps := 0
var _pending := -1
var _snap_x := PackedFloat32Array()
var _snap_z := PackedFloat32Array()
var _snap_size: float = 0.0
var _snap_ratio: float = -1.0
var _warned := PackedInt32Array()
## Attacks that landed (hit or not) and attacks the boss's death cancelled: dodge rates and
## averages count only landed attacks, so a cancelled one is never a "dodge".
var _resolved := PackedInt32Array()
var _cancelled := PackedInt32Array()
var _hits := PackedInt32Array()
var _knocked := PackedInt32Array()
var _still := PackedInt32Array()
var _still_known := PackedInt32Array()
var _min_gap: float = INF
var _strafe_metres: float = 0.0
var _strafe_steps := 0
var _phase_steps := PackedInt32Array()
var _start_total := -1
var _order := ""
var _snap_z0: float = 0.0
var _snap_depth: float = 0.0
## [phase * KINDS.size() + kind] warnings.
var _phase_kinds := PackedInt32Array()
var _smash_ready := 0
var _dodges := PackedInt32Array([0, 0])
var _close_steps := 0
var _near_gap: float = 0.0
var _phase_at := PackedFloat32Array()
var _alert_at := {}
## Smashes: the gap (army front to boss front) when each was warned, and the share of the field
## each took (knocked / field when warned), summed over landed smashes.
var _smash_gap := PackedFloat32Array()
var _share_sum := PackedFloat32Array()
## P4-A4: per landed attack [kind, knocked, power and reserve when warned, power and reserve right
## after it landed (the field refills from the reserve in the same step)], and the army at the end.
var _hit_log := []
var _snap_power: float = 0.0
var _snap_reserve := 0


func _init(registry: DataRegistry) -> void:
	var kinds := SimEventBuffer.Kind
	_warn_kind = [
		kinds["BOSS_TELEGRAPH"],
		kinds.get("BOSS_JUMP_TELEGRAPH", -1),
		kinds.get("BOSS_SMASH_TELEGRAPH", -1),
	]
	_hit_kind = [
		kinds["BOSS_CHARGE_HIT"],
		kinds.get("BOSS_JUMP_LANDED", -1),
		kinds.get("BOSS_SMASH_LANDED", -1),
	]
	_near_gap = registry.bosses[0].near_gap
	_cancel_kind = kinds.get("BOSS_ATTACK_CANCELLED", -1)
	_unit_radius = registry.units[registry.battle.squad_unit].radius
	for k in KINDS.size():
		_warned.append(0)
		_hits.append(0)
		_resolved.append(0)
		_cancelled.append(0)
		_knocked.append(0)
		_still.append(0)
		_still_known.append(0)


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	for e in events.count:
		var kind := events.kind[e]
		if kind == SimEventBuffer.Kind.BOSS_SPAWNED:
			_spawned = true
			_start_total = world.soldier_total
		var warn := _warn_kind.find(kind)
		if warn >= 0:
			_on_warning(world, warn, events.ival[e])
		var hit := _hit_kind.find(kind)
		if hit >= 0 and _pending == hit:
			_log_hit(world, hit, int(events.value[e]))
			_on_hit(hit, int(events.value[e]), events.x[e], events.z[e])
		if kind == _cancel_kind and _pending >= 0:
			_cancelled[_pending] += 1
			_pending = -1
		_on_feedback(world, events, e)
	if not _spawned or not world.boss.active:
		return
	_steps += 1
	var boss := world.boss
	while _phase_steps.size() <= boss.phase:
		_phase_steps.append(0)
	_phase_steps[boss.phase] += 1
	if _pending >= 0 or not _between_attacks(boss):
		return
	if _army_front(world) - (boss.z + boss.depth * 0.5) <= _near_gap + CLOSE_MARGIN:
		_close_steps += 1
	var moved := absf(boss.x - boss.prev_x)
	if moved > 1e-4:
		_strafe_metres += moved
		_strafe_steps += 1
	# Backing off after an attack starts inside the army; only the approach counts.
	if boss.z >= boss.prev_z - 1e-6:
		_min_gap = minf(_min_gap, _army_front(world) - (boss.z + boss.depth * 0.5))


func _on_warning(world: SimWorld, kind: int, phase: int) -> void:
	_pending = kind
	_warned[kind] += 1
	_order += "CJS"[kind]
	_snap_x = world.soldier_x
	_snap_z = world.soldier_z
	_snap_power = world.power
	_snap_reserve = world.reserve_count
	var boss := world.boss
	match kind:
		0:
			_snap_size = boss.strip_width * 0.5
		1:
			_snap_size = _read(boss, "jump_radius", 0.0)
		2:
			_snap_size = boss.smash_width * 0.5
			_snap_z0 = boss.target_z
			_snap_depth = boss.smash_depth
	_snap_ratio = _read(boss, "attack_hit_ratio", -1.0)
	if kind == 2:
		_smash_gap.append(_army_front(world) - boss.target_z)
	var slot := phase * KINDS.size() + kind
	while _phase_kinds.size() <= slot:
		_phase_kinds.append(0)
	_phase_kinds[slot] += 1
	if "smash_ready" in boss and boss.get("smash_ready"):
		_smash_ready += 1


## Dodge feedback, phase changes and the enrage's announcements, with the fight time they came at.
func _on_feedback(world: SimWorld, events: SimEventBuffer, e: int) -> void:
	var kind := events.kind[e]
	var kinds := SimEventBuffer.Kind
	if kind == kinds.get("BOSS_DODGED", -1):
		_dodges[events.ival[e]] += 1
	elif kind == SimEventBuffer.Kind.BOSS_PHASE_CHANGED:
		while _phase_at.size() < events.ival[e]:
			_phase_at.append(snappedf(world.boss.fight_seconds, 0.01))
	elif kind == kinds.get("BOSS_ENRAGED", -1):
		_alert_at[str(events.ival[e])] = snappedf(world.boss.fight_seconds, 0.01)


func _log_hit(world: SimWorld, kind: int, knocked: int) -> void:
	var after := [roundi(world.power), world.reserve_count]
	_hit_log.append([kind, knocked, roundi(_snap_power), _snap_reserve] + after)


## Soldiers the attack would have taken from the squad as it stood when warned.
func _on_hit(kind: int, knocked: int, x: float, z: float) -> void:
	_pending = -1
	_resolved[kind] += 1
	_knocked[kind] += knocked
	while _share_sum.size() <= kind:
		_share_sum.append(0.0)
	_share_sum[kind] += float(knocked) / maxf(_snap_x.size(), 1.0)
	_hits[kind] += 1 if knocked > 0 else 0
	if _snap_ratio < 0.0:
		return
	var inside := 0
	for i in _snap_x.size():
		var reach := _snap_size + _unit_radius
		match kind:
			0:
				inside += 1 if absf(_snap_x[i] - x) <= reach else 0
			1:
				inside += 1 if Vector2(_snap_x[i] - x, _snap_z[i] - z).length() <= reach else 0
			2:
				var r := _unit_radius
				var zi := _snap_z[i]
				var in_z := zi >= _snap_z0 - r and zi <= _snap_z0 + _snap_depth + r
				inside += 1 if in_z and absf(_snap_x[i] - x) <= reach else 0
	var cap := maxi(1, floori(_snap_x.size() * _snap_ratio + 1e-6))
	_still[kind] += mini(inside, cap)
	_still_known[kind] += 1


## Older boss versions have no `attacking`; there the boss is between attacks only while it rests
## at home (BossSim.State.IDLE was 1, now REST) or walks in.
static func _between_attacks(boss: BossReadout) -> bool:
	if "attacking" in boss:
		return not boss.get("attacking")
	return boss.state <= 1


static func _army_front(world: SimWorld) -> float:
	var front := 0.0
	for z in world.soldier_z:
		front = minf(front, z)
	return front


static func _read(boss: BossReadout, property: String, fallback: float) -> float:
	return boss.get(property) if property in boss else fallback


func add_to(result: Dictionary, world: SimWorld) -> void:
	if not _spawned:
		return
	var attacks := {}
	for k in KINDS.size():
		attacks[KINDS[k]] = {
			"warned": _warned[k],
			"resolved": _resolved[k],
			"cancelled": _cancelled[k],
			"hit": _hits[k],
			"knocked": _knocked[k],
			"still_knocked": _still[k] if _still_known[k] > 0 else -1,
			"still_known": _still_known[k],
		}
	result["boss_attack_stats"] = attacks
	result["boss_hit_log"] = _hit_log
	result["boss_end_army"] = [world.soldier_count, world.reserve_count, roundi(world.power)]
	result["boss_order"] = _order
	result["boss_lost"] = _start_total - world.soldier_total
	result["boss_min_gap"] = snappedf(_min_gap, 0.01) if _min_gap < INF else -1.0
	result["boss_strafe_m"] = snappedf(_strafe_metres, 0.01)
	result["boss_strafe_s"] = snappedf(_strafe_steps * SimWorld.DT, 0.01)
	result["boss_enrage_end"] = snappedf(world.boss.enrage_level, 0.01)
	result["boss_phase_kinds"] = Array(_phase_kinds)
	result["boss_smash_ready"] = _smash_ready
	result["boss_dodges"] = {"perfect": _dodges[0], "partial": _dodges[1]}
	result["boss_close_share"] = snappedf(_close_steps / maxf(_steps, 1.0), 0.001)
	result["boss_phase_at"] = Array(_phase_at)
	result["boss_alert_at"] = _alert_at
	result["boss_smash_gaps"] = Array(_smash_gap).map(
		func(g: float) -> float: return snappedf(g, 0.01)
	)
	result["boss_share_sum"] = Array(_share_sum).map(
		func(v: float) -> float: return snappedf(v, 1e-4)
	)
	result["boss_phase_s"] = Array(_phase_steps).map(
		func(n: int) -> float: return snappedf(n * SimWorld.DT, 0.01)
	)
