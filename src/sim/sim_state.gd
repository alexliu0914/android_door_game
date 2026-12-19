class_name SimState
extends RefCounted
## All mutable state of one run, shared by the sim systems. Only sim/ touches it; view/ and ui/
## see SimWorld's read-only properties instead.

const DT := 1.0 / 60.0
## Most shots one volley can have (units.schema.json shots max): the pellet axis of the volley
## table and of unit_drift.
const MAX_SHOTS := 16
## Gates, crates and the boss.
const EATER_CAPACITY := GateStore.CAPACITY + CrateStore.CAPACITY + 1

var registry: DataRegistry
var battle: BattleDef
var config: RunConfig
## The level being played (BATTLE mode; STRESS keeps the first level only for its numbers).
var level: LevelDef
var rng: SimRng
var events := SimEventBuffer.new()

var soldiers := SoldierStore.new()
var enemies := EnemyStore.new()
var projectiles := ProjectileStore.new()
var gates: GateStore
var crates := CrateStore.new()
var hazards := HazardStore.new()
var soldier_grid: ColumnGrid
var enemy_grid: ColumnGrid

var phase: int = 0
var step_index: int = 0
var squad_x: float = 0.0
var prev_squad_x: float = 0.0
var scroll_distance: float = 0.0
## Metres per second the world moves towards the squad: battle.json's, 0 once the boss is here.
var scroll_speed: float = 0.0
var invincible: bool = false
## Soldiers waiting off the field, per unit type (index = type_id).
var reserve_by_type := PackedInt32Array()
## Additive team bonuses from gates, capped by gates.json.
var atk_bonus: float = 0.0
var spd_bonus: float = 0.0
var range_bonus: float = 0.0
## Set when the army changed; SquadSim then re-assigns formation slots before moving.
var formation_dirty: bool = false
## Half-width of the formation by slots (outermost slot plus radius), the lane clamp.
var formation_extent: float = 0.0
## Round formation (D23): hexagonal grid points nearest the centre first, enough for a full field.
var circle_slots := PackedVector2Array()
var pending_spawns: int = 0
## Seconds of the level so far; stops when the boss arrives. LevelDirector's schedule reads it.
var level_time: float = 0.0
## Gate rows, barrel rows and spike traps of this run in entry order (EncounterSchedule, D24),
## drawn once at the start; schedule_next is the next entry LevelDirector has not released yet.
var schedule_time := PackedFloat32Array()
var schedule_kind := PackedInt32Array()
var schedule_next: int = 0
## Waves and scheduled gate rows released so far (LevelDirector).
var waves_spawned: int = 0
var rows_scheduled: int = 0
## Barrel rows due by the schedule so far, and rows due but waiting for room in the CrateStore.
var crates_scheduled: int = 0
var pending_crates: int = 0
## Seconds the next waiting barrel row is overdue: it is placed that much further along the lane,
## so a row due before the start (negative first_at) is already on its way.
var barrel_lead: float = 0.0
## Spike traps due so far, waiting for room, and the overdue seconds of the next (as barrels).
var spikes_scheduled: int = 0
var pending_spikes: int = 0
var spike_lead: float = 0.0
## Index into battle.json's weapon_tiers (P3-14); barrels with a WEAPON reward raise it.
var weapon_tier: int = 0
## Weapon barrels placed so far, in any row and in the early rows (P4-A4.5): the early rows stop
## at obstacles.early_weapon_max, and a run with none yet is offered one (weapon_offer_by).
var weapons_offered: int = 0
var early_weapons: int = 0
## The boss (BossSim, ARCHITECTURE.md 4.10): on the field from the boss fight's start until it dies.
var boss_active: bool = false
var boss_hp: float = 0.0
var boss_max_hp: float = 0.0
var boss_phase: int = 0
## BossSim.State.
var boss_state: int = 0
var boss_x: float = 0.0
var boss_z: float = 0.0
var boss_prev_x: float = 0.0
var boss_prev_z: float = 0.0
## Seconds left in the current state (IDLE, TELEGRAPH).
var boss_timer: float = 0.0
## Where the telegraphed charge will run, chosen when the warning starts.
var boss_target_x: float = 0.0
## Phase whose numbers the attack under way uses: the phase it was warned in, so a phase change
## mid-attack only takes effect from the next warning.
var boss_attack_phase: int = 0
## Width of the warned strip, or radius of the warned circle, of the attack under way, fixed when
## the warning starts (D24, P4-A).
var boss_strip: float = 0.0
## Warnings so far this fight.
var boss_attacks: int = 0
## Seconds since the boss appeared; drives its enrage (the fight's time limit).
var boss_time: float = 0.0
## P4-A (ARCHITECTURE.md 4.13). BossMotion.Move, and seconds left of its HOLD.
var boss_move: int = 0
var boss_move_timer: float = 0.0
## Where the current walk heads, and the sideways speed the boss has built up.
var boss_goal_x: float = 0.0
var boss_goal_z: float = 0.0
var boss_vx: float = 0.0
## Distance the boss keeps between the army's front and its own front between attacks.
var boss_gap: float = 0.0
## BossAttack.Kind of the attack under way, or of the last one; -1 before the first.
var boss_attack_kind: int = -1
## Locked when a warning starts (with boss_target_x, boss_strip and boss_attack_phase): the jump's
## landing z, the share of the field the attack may take and the warning's length.
var boss_target_z: float = 0.0
var boss_hit_ratio: float = 0.0
var boss_warn_total: float = 0.0
## Where a jump took off and how many seconds it has flown.
var boss_from_x: float = 0.0
var boss_from_z: float = 0.0
var boss_jump_t: float = 0.0
## P4-A2 (ARCHITECTURE.md 4.15). The tracking offset of the current leg and seconds until the boss
## may re-aim at the squad.
var boss_track_off: float = 0.0
var boss_retarget: float = 0.0
## Locked with the warning (BossDodge): soldiers the attack would take were the army to stay as it
## stood, whether it can be dodged at all, and where the squad stood.
var boss_expected_loss: int = 0
var boss_dodgeable: bool = false
var boss_warn_squad_x: float = 0.0
## Whether the smash could be chosen when the last attack was chosen (for the bot statistics).
var boss_smash_ready: bool = false
## BossSim.Alert bits already announced this fight (time pressure, full enrage).
var boss_alerts: int = 0
## P4-A5 (ARCHITECTURE.md 4.18, BossRefill). Steps the reserve still waits after the last casualty
## of the boss fight, and the soldiers' worth of refill gathered since (one joins per whole 1).
var boss_refill_wait: int = 0
var boss_refill_credit: float = 0.0
## The fight's one emergency reinforcement: whether it was spent and how many it sent.
var boss_rescue_used: bool = false
var boss_rescue_size: int = 0
## D33: the first fully enraged charge that took anyone ended the ordinary refill for this fight
## (the reinforcement stays). boss_attack_full is locked with the warning like the rest of the
## attack: whether the charge under way was warned fully enraged and as wide as the lane.
var boss_refill_stopped: bool = false
var boss_attack_full: bool = false
## The run was lost with soldiers still in the reserve: the field emptied after the reinforcement.
var front_wiped: bool = false
## Debug commands copied from SimInput every step: a forced BossAttack.Force and a boss that
## stays where it is between attacks.
var boss_debug_attack: int = 0
var boss_debug_hold: bool = false
## Debug aim limit in degrees copied from SimInput every step (BossAim); -1 uses battle.json's.
var boss_debug_aim: float = -1.0
## Short boosts from supply crates (P3-9): the bonus and the seconds it has left. They add to the
## gate bonuses of the same kind and are not limited by their caps.
var buff_atk: float = 0.0
var buff_atk_left: float = 0.0
var buff_spd: float = 0.0
var buff_spd_left: float = 0.0
## Set for good when the level's run-up ends and the boss fight begins.
var boss_started: bool = false
## Rows generated so far (each row's id), and rows due but waiting for room in the GateStore.
var gate_rows_spawned: int = 0
var pending_gate_rows: int = 0
## Kills in a row, each within combo_window of the last (display only, P3-6).
var combo: int = 0
var combo_timer: float = 0.0
var best_combo: int = 0
## Most soldiers (field plus reserve) the army has had at the end of a step.
var peak_soldiers: int = 0
var filler_cursor: int = 0
## Per enemy, the soldier it touches this step or -1 (EnemySim scratch).
var enemy_target := PackedInt32Array()
## Per enemy, the furthest z it may advance to this step without passing a soldier it would
## otherwise step clean through, or INF (EnemySim scratch).
var enemy_stop_z := PackedFloat32Array()
## Per projectile, the enemy its path hits this step or -1 (ProjectileSim scratch).
var projectile_target := PackedInt32Array()
## Per projectile, where its path ends this step (ProjectileSim scratch).
var projectile_to_z := PackedFloat32Array()
## Per projectile, the enemy grid cells its query covers: first and last column, first and last
## band, 4 entries each (ProjectileSim scratch).
var projectile_cells := PackedInt32Array()
## Per projectile, the eater (index into the eater_* lists) its path reaches this step or -1
## (ProjectileSim scratch).
var projectile_gate := PackedInt32Array()
## Per projectile, the z where its path meets that eater (ProjectileSim scratch).
var projectile_eater_entry := PackedFloat32Array()
## Per projectile, the z the projectile has reached when it first touches that enemy
## (ProjectileSim scratch). The larger z is met first; the gate comparison uses the same scale.
var projectile_entry := PackedFloat32Array()
## Objects that eat bullets this step (ProjectileSim scratch, ARCHITECTURE.md 4.10): their
## ProjectileSim.Eater kind, index in their own store, x range and z range (front is the larger z).
var eater_kind := PackedInt32Array()
var eater_index := PackedInt32Array()
var eater_x0 := PackedFloat32Array()
var eater_x1 := PackedFloat32Array()
var eater_front := PackedFloat32Array()
var eater_back := PackedFloat32Array()
var eater_count: int = 0

## WeaponSim volley scratch, one entry per (unit type, pellet, enemy grid column) cell; pellet
## is the shot's place in a fan (0 for every shot of a unit without spread). A cell is live
## for this step when its stamp equals volley_epoch, so nothing needs clearing between steps.
## Shots fired into the cell so far, and the projectile index of its last bullet.
var volley_stamp := PackedInt32Array()
var volley_shots := PackedInt32Array()
var volley_last := PackedInt32Array()
var volley_epoch: int = 0

# Counters (part of the state hash, shown by the debug menu).
var kills: int = 0
var shots_fired: int = 0
var enemies_spawned: int = 0
var enemies_escaped: int = 0
var projectile_overflow: int = 0

# Per-type values copied out of the definitions, so hot loops index packed arrays instead of
# dereferencing objects.
var unit_radius := PackedFloat32Array()
var unit_damage := PackedFloat32Array()
var unit_cooldown := PackedFloat32Array()
var unit_range := PackedFloat32Array()
## damage x shots x fire rate, the base of the power number.
var unit_dps := PackedFloat32Array()
var unit_shots := PackedInt32Array()
var unit_row_priority := PackedInt32Array()
var unit_projectile_speed := PackedFloat32Array()
var unit_projectile_radius := PackedFloat32Array()
## Per (unit type, pellet): sideways drift of that pellet of a volley, tan of its angle in the fan.
var unit_drift := PackedFloat32Array()
## Per unit type: 1 if its volley fans out (each pellet has its own volley cell), else 0.
var unit_fans := PackedInt32Array()
var enemy_radius := PackedFloat32Array()
## Metres an enemy of each type advances in one step: (speed + scroll) x DT.
var enemy_step := PackedFloat32Array()
var enemy_melee_dps := PackedFloat32Array()
var enemy_armor := PackedFloat32Array()
var max_unit_radius: float = 0.0
var max_enemy_radius: float = 0.0
var max_projectile_radius: float = 0.0
## The furthest any enemy can move in one step, bounds how far past a bullet's reach an enemy's
## end position can lie while its path still touched the bullet's.
var max_enemy_step: float = 0.0


func _init(p_config: RunConfig, p_registry: DataRegistry) -> void:
	config = p_config
	registry = p_registry
	battle = p_registry.battle
	var level_index := p_registry.level_index(p_config.level_id)
	if level_index < 0:
		# assert() is stripped from release builds, so the typo is logged; the run still needs a level.
		push_error("no level '%s' in levels.json; playing the first level" % p_config.level_id)
		level_index = 0
	level = p_registry.levels[level_index]
	rng = SimRng.new(p_config.run_seed)
	EncounterSchedule.build(p_registry, level, rng, schedule_time, schedule_kind)
	scroll_speed = battle.scroll_speed
	gates = GateStore.new()
	var z_from := battle.spawn_z - battle.spawn_depth - 1.0
	var z_to := battle.despawn_z + 1.0
	soldier_grid = ColumnGrid.new(battle.lane_width, z_from, z_to, SoldierStore.CAPACITY)
	enemy_grid = ColumnGrid.new(battle.lane_width, z_from, z_to, EnemyStore.CAPACITY)
	enemy_target.resize(EnemyStore.CAPACITY)
	enemy_stop_z.resize(EnemyStore.CAPACITY)
	projectile_target.resize(ProjectileStore.CAPACITY)
	projectile_gate.resize(ProjectileStore.CAPACITY)
	projectile_entry.resize(ProjectileStore.CAPACITY)
	projectile_eater_entry.resize(ProjectileStore.CAPACITY)
	projectile_to_z.resize(ProjectileStore.CAPACITY)
	projectile_cells.resize(ProjectileStore.CAPACITY * 4)
	for array: Variant in [eater_kind, eater_index, eater_x0, eater_x1, eater_front, eater_back]:
		array.resize(EATER_CAPACITY)
	reserve_by_type.resize(registry.units.size())
	# Two halves: shots headed for the boss's line or not aiming, and shots flying away from the
	# boss while aiming is on (WeaponSim.Key.AWAY).
	var volley_cells := 2 * registry.units.size() * MAX_SHOTS * enemy_grid.columns
	volley_stamp.resize(volley_cells)
	volley_shots.resize(volley_cells)
	volley_last.resize(volley_cells)
	_cache_definitions()
	if battle.formation_shape == BattleDef.SHAPE_CIRCLE:
		circle_slots = Formation.hex_points(battle.formation_spacing, SoldierStore.CAPACITY)


func half_lane() -> float:
	return battle.lane_width * 0.5


func boss_def() -> BossDef:
	return registry.bosses[level.boss]


## Level progress p, 0..1.
func progress() -> float:
	return level.progress(level_time)


func hp_scale() -> float:
	return level.hp_scale(progress())


## Changes how fast the world scrolls; every enemy's per-step move follows.
func set_scroll_speed(speed: float) -> void:
	scroll_speed = speed
	for i in registry.enemies.size():
		enemy_step[i] = (registry.enemies[i].speed + speed) * DT


## Pellet k of a volley of `shots` spreads evenly from -spread/2 to +spread/2.
static func _pellet_drift(def: UnitDef, k: int) -> float:
	if def.shots <= 1 or def.spread_deg <= 0.0 or k >= def.shots:
		return 0.0
	var angle := -def.spread_deg * 0.5 + k * def.spread_deg / float(def.shots - 1)
	return tan(deg_to_rad(angle))


func _cache_definitions() -> void:
	for def in registry.units:
		unit_radius.append(def.radius)
		unit_damage.append(def.damage)
		unit_cooldown.append(1.0 / def.fire_rate)
		unit_range.append(def.attack_range)
		unit_dps.append(def.damage * def.shots * def.fire_rate)
		unit_shots.append(def.shots)
		unit_row_priority.append(def.row_priority)
		unit_projectile_speed.append(def.projectile_speed)
		unit_projectile_radius.append(def.projectile_radius)
		unit_fans.append(1 if def.spread_deg > 0.0 and def.shots > 1 else 0)
		for k in MAX_SHOTS:
			unit_drift.append(_pellet_drift(def, k))
		max_unit_radius = maxf(max_unit_radius, def.radius)
		max_projectile_radius = maxf(max_projectile_radius, def.projectile_radius)
	for def in registry.enemies:
		enemy_radius.append(def.radius)
		enemy_step.append((def.speed + battle.scroll_speed) * DT)
		enemy_melee_dps.append(def.melee_dps)
		enemy_armor.append(def.armor)
		max_enemy_radius = maxf(max_enemy_radius, def.radius)
		max_enemy_step = maxf(max_enemy_step, (def.speed + battle.scroll_speed) * DT)
