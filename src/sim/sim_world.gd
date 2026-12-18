class_name SimWorld
extends RefCounted
## Entry point of the battle simulation (ARCHITECTURE.md 4.1). All mutable state lives in a
## private SimState; everything public is read-only. Array properties return copies, because
## Godot passes packed arrays by reference and a caller could otherwise write into the sim.

## LOST and WON end the run; BOSS is the fight that follows the level's run-up.
enum Phase { RUNNING, LOST, BOSS, WON }

const DT := SimState.DT

var phase: Phase:
	get:
		return _state.phase as Phase
var step_index: int:
	get:
		return _state.step_index
var run_seed: int:
	get:
		return _state.config.run_seed
var mode: RunConfig.Mode:
	get:
		return _state.config.mode
var lane_width: float:
	get:
		return _state.battle.lane_width
## Current scroll speed: battle.json's during the run-up, 0 during the boss fight.
var scroll_speed: float:
	get:
		return _state.scroll_speed
## Metres the world has scrolled towards the squad; view moves the ground markings with it.
var scroll_distance: float:
	get:
		return _state.scroll_distance
## How far the squad centre can go from the middle (SquadSim.lane_limit): the formation's
## extent in from the wall, less what squeezing against it allows.
var squad_reach: float:
	get:
		return SquadSim.lane_limit(_state)
var squad_x: float:
	get:
		return _state.squad_x
var prev_squad_x: float:
	get:
		return _state.prev_squad_x
## Soldiers waiting off the field.
var reserve_count: int:
	get:
		return ArmyOps.reserve_total(_state)
## Field plus reserve.
var soldier_total: int:
	get:
		return ArmyOps.total_soldiers(_state)
## HUD power (GAME_BALANCE.md section 2), field soldiers only.
var power: float:
	get:
		return ArmyOps.power(_state)
## The same without crate boosts (ArmyOps.lasting_power).
var lasting_power: float:
	get:
		return ArmyOps.lasting_power(_state)
var atk_bonus: float:
	get:
		return _state.atk_bonus
var spd_bonus: float:
	get:
		return _state.spd_bonus
var range_bonus: float:
	get:
		return _state.range_bonus
## Index into battle.json's weapon_tiers (P3-14), and that tier's bullet look for the view.
var weapon_tier: int:
	get:
		return _state.weapon_tier
var weapon_look: int:
	get:
		return _state.battle.weapon_look[_state.weapon_tier]
## Short boosts from supply crates and the seconds they have left (P3-9).
var buff_atk: float:
	get:
		return _state.buff_atk
var buff_atk_left: float:
	get:
		return _state.buff_atk_left
var buff_spd: float:
	get:
		return _state.buff_spd
var buff_spd_left: float:
	get:
		return _state.buff_spd_left
## Most soldiers (field plus reserve) the army has had.
var peak_soldiers: int:
	get:
		return _state.peak_soldiers
## Kills in a row, each within battle.json's combo window of the last; 0 once it lapsed.
var combo: int:
	get:
		return _state.combo
var best_combo: int:
	get:
		return _state.best_combo
## The level's progress, power curve and boss switch.
var level: LevelReadout:
	get:
		return _level
## Supply crates on the lane.
var crates: CrateReadout:
	get:
		return _crates
## Spike traps on the lane (P3-16).
var hazards: HazardReadout:
	get:
		return _hazards
## The boss of the level's final fight.
var boss: BossReadout:
	get:
		return _boss
var pending_spawns: int:
	get:
		return _state.pending_spawns
var kills: int:
	get:
		return _state.kills
var shots_fired: int:
	get:
		return _state.shots_fired
var enemies_spawned: int:
	get:
		return _state.enemies_spawned
var enemies_escaped: int:
	get:
		return _state.enemies_escaped
var projectile_overflow: int:
	get:
		return _state.projectile_overflow

var soldier_count: int:
	get:
		return _state.soldiers.count
var soldier_x: PackedFloat32Array:
	get:
		return _state.soldiers.pos_x.slice(0, soldier_count)
var soldier_z: PackedFloat32Array:
	get:
		return _state.soldiers.pos_z.slice(0, soldier_count)
## Each soldier's SoldierStore.ident (P4-A2): who stands at each index, for the view to follow one
## soldier across swap-removes.
var soldier_ident: PackedInt32Array:
	get:
		return _state.soldiers.ident.slice(0, soldier_count)
var soldier_prev_x: PackedFloat32Array:
	get:
		return _state.soldiers.prev_x.slice(0, soldier_count)
var soldier_prev_z: PackedFloat32Array:
	get:
		return _state.soldiers.prev_z.slice(0, soldier_count)
var soldier_hp: PackedFloat32Array:
	get:
		return _state.soldiers.hp.slice(0, soldier_count)

var enemy_count: int:
	get:
		return _state.enemies.count
var enemy_type: PackedInt32Array:
	get:
		return _state.enemies.type_id.slice(0, enemy_count)
var enemy_x: PackedFloat32Array:
	get:
		return _state.enemies.pos_x.slice(0, enemy_count)
var enemy_z: PackedFloat32Array:
	get:
		return _state.enemies.pos_z.slice(0, enemy_count)
var enemy_prev_x: PackedFloat32Array:
	get:
		return _state.enemies.prev_x.slice(0, enemy_count)
var enemy_prev_z: PackedFloat32Array:
	get:
		return _state.enemies.prev_z.slice(0, enemy_count)
var enemy_hp: PackedFloat32Array:
	get:
		return _state.enemies.hp.slice(0, enemy_count)
var enemy_last_hit_step: PackedInt32Array:
	get:
		return _state.enemies.last_hit_step.slice(0, enemy_count)

var projectile_count: int:
	get:
		return _state.projectiles.count
var projectile_x: PackedFloat32Array:
	get:
		return _state.projectiles.pos_x.slice(0, projectile_count)
var projectile_z: PackedFloat32Array:
	get:
		return _state.projectiles.pos_z.slice(0, projectile_count)
var projectile_visual_count: PackedInt32Array:
	get:
		return _state.projectiles.visual_count.slice(0, projectile_count)
## The weapon look each bullet was fired with (P3-14).
var projectile_look: PackedInt32Array:
	get:
		return _state.projectiles.look.slice(0, projectile_count)
## Sideways metres per metre along -z of each bullet (fan pellets, boss-fight aim; P4-A3).
var projectile_drift: PackedFloat32Array:
	get:
		return _state.projectiles.drift.slice(0, projectile_count)
## tan of the boss-fight aim limit this step (BossAim.limit): 0 while soldiers shoot straight.
## The view turns the soldiers' bodies with it and BossAim.drift.
var boss_aim_limit: float:
	get:
		return BossAim.limit(_state)
## The aim limit battle.json sets, in degrees (the Debug Menu's "正式" choice).
var boss_aim_data_deg: float:
	get:
		return _state.battle.boss_aim_max_deg
var projectile_prev_x: PackedFloat32Array:
	get:
		return _state.projectiles.prev_x.slice(0, projectile_count)
var projectile_prev_z: PackedFloat32Array:
	get:
		return _state.projectiles.prev_z.slice(0, projectile_count)

## The run's encounter schedule (D24): entry times and EncounterSchedule.Kind, in order. Copies.
var schedule_times: PackedFloat32Array:
	get:
		return _state.schedule_time.duplicate()
var schedule_kinds: PackedInt32Array:
	get:
		return _state.schedule_kind.duplicate()

## Gates in flight (ARCHITECTURE.md 4.9); the arrays below have one entry per gate.
var gate_count: int:
	get:
		return _state.gates.count
## Row of each gate; with its x_min it tells the view which gate a slot shows.
var gate_row: PackedInt32Array:
	get:
		return _state.gates.row.slice(0, gate_count)
var gate_x_min: PackedFloat32Array:
	get:
		return _state.gates.x_min.slice(0, gate_count)
var gate_x_max: PackedFloat32Array:
	get:
		return _state.gates.x_max.slice(0, gate_count)
var gate_z: PackedFloat32Array:
	get:
		return _state.gates.z.slice(0, gate_count)
var gate_prev_z: PackedFloat32Array:
	get:
		return _state.gates.prev_z.slice(0, gate_count)
## GateEffect.Kind of each gate.
var gate_effect: PackedInt32Array:
	get:
		return _state.gates.effect.slice(0, gate_count)
## The value the gate would apply now (the ladder value at its current level).
var gate_value: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		for i in gate_count:
			out.append(_state.gates.value(i))
		return out
## Unit type each UNIT gate adds; -1 for other gates.
var gate_unit: PackedInt32Array:
	get:
		return _state.gates.unit.slice(0, gate_count)
## A sealed gate's hit points left and at the start; 0 for gates that never were sealed.
var gate_seal_hp: PackedFloat32Array:
	get:
		return _state.gates.seal_hp.slice(0, gate_count)
var gate_seal_max: PackedFloat32Array:
	get:
		return _state.gates.seal_max.slice(0, gate_count)
## The value at the top of each gate's ladder (its current value for a plain gate).
var gate_top_value: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		var g := _state.gates
		for i in gate_count:
			out.append(g.base[i] + (g.levels[i] - 1) * g.step[i])
		return out
## Soldiers each gate gives if passed now, as its label shows it (ArmyOps.soldier_gain); NAN for
## bonuses. A multiplier's counts at most a full field (P4-A1.5).
var gate_gain: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		var g := _state.gates
		var total := ArmyOps.total_soldiers(_state)
		for i in gate_count:
			var value := GateSim.applied_value(_state, g.effect[i], g.value(i))
			out.append(ArmyOps.soldier_gain(total, g.effect[i], value))
		return out
## The same at the top of each gate's ladder: what a growth gate offers when filled.
var gate_max_gain: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		var g := _state.gates
		var total := ArmyOps.total_soldiers(_state)
		for i in gate_count:
			var top := g.base[i] + (g.levels[i] - 1) * g.step[i]
			top = GateSim.applied_value(_state, g.effect[i], top)
			out.append(ArmyOps.soldier_gain(total, g.effect[i], top))
		return out
## A risk gate's spawn-time comparable safe gain (what the row's best plain gate gave when made,
## P4-A1.5), the generator's base; NAN when nothing compares. The gold frame: gate_beats_safe.
var gate_compare_gain: PackedFloat32Array:
	get:
		return _state.gates.compare_gain.slice(0, gate_count)
## 1 for each growth gate that now gives more than its row's best comparable safe gate, read live
## (GateGold, D30): the gold frame.
var gate_beats_safe: PackedByteArray:
	get:
		return GateGold.beats_safe(_state)
var gate_is_growth: Array[bool]:
	get:
		var out: Array[bool] = []
		for i in gate_count:
			out.append(_state.gates.is_growth(i))
		return out
var gate_level: PackedInt32Array:
	get:
		return _state.gates.level.slice(0, gate_count)
## Number of levels of each gate's ladder (1 for a plain gate).
var gate_levels: PackedInt32Array:
	get:
		return _state.gates.levels.slice(0, gate_count)
## How far up its ladder each gate stands, level / (levels - 1), 0 to 1; 1 for plain gates.
var gate_progress: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		var g := _state.gates
		for i in gate_count:
			out.append(float(g.level[i]) / float(g.levels[i] - 1) if g.is_growth(i) else 1.0)
		return out

var _state: SimState
var _level: LevelReadout
var _crates: CrateReadout
var _boss: BossReadout
var _hazards: HazardReadout


func _init(config: RunConfig, registry: DataRegistry) -> void:
	assert(registry.is_valid(), "SimWorld needs a registry without errors")
	_state = SimState.new(config, registry)
	_level = LevelReadout.new(_state)
	_crates = CrateReadout.new(_state)
	_boss = BossReadout.new(_state)
	_hazards = HazardReadout.new(_state)
	var b := registry.battle
	var start := b.stress_soldiers
	if config.mode == RunConfig.Mode.BATTLE:
		start = b.start_soldiers + config.extra_soldiers
	ArmyOps.add_soldiers(_state, b.squad_unit, start)
	_state.peak_soldiers = ArmyOps.total_soldiers(_state)
	# The starting squad was always there; only later arrivals get a landing effect.
	_state.events.clear()


## Advances one fixed step of DT seconds, in the order of ARCHITECTURE.md 4.2. A finished run
## does not change any more.
func step(input: SimInput) -> void:
	var s := _state
	if s.phase == Phase.LOST or s.phase == Phase.WON:
		return
	s.step_index += 1
	s.invincible = input.invincible or s.config.mode == RunConfig.Mode.STRESS
	s.boss_debug_attack = input.boss_attack
	s.boss_debug_hold = input.boss_hold
	s.boss_debug_aim = input.boss_aim_deg
	LevelDirector.run(s, input)
	SquadSim.run(s, input)
	EnemySim.run(s)
	BossSim.debug(s, input.boss_phase_to, input.boss_time_to)
	BossSim.run(s)
	WeaponSim.run(s)
	ProjectileSim.run(s)
	GateSim.run(s)
	CrateSim.run(s)
	HazardSim.run(s)
	CleanupSim.run(s)
	if s.config.mode == RunConfig.Mode.STRESS:
		StressSim.run(s)
	s.scroll_distance += s.scroll_speed * DT


## English name of a unit type for 3D labels ("SHOTGUN").
func unit_label(type: int) -> String:
	return _state.registry.units[type].label


func state_hash() -> int:
	return StateHasher.hash_state(_state)


## Hands over the events gathered since the last call and keeps the caller's buffer, emptied,
## for the next ones. Swapping avoids copying and allocating.
func drain_events(into: SimEventBuffer) -> SimEventBuffer:
	var full := _state.events
	into.clear()
	_state.events = into
	return full
