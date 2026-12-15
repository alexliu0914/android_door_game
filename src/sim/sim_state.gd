class_name SimState
extends RefCounted
## All mutable state of one run, shared by the sim systems. Only sim/ touches it; view/ and ui/
## see SimWorld's read-only properties instead.

const DT := 1.0 / 60.0

var registry: DataRegistry
var battle: BattleDef
var config: RunConfig
var rng: SimRng
var events := SimEventBuffer.new()

var soldiers := SoldierStore.new()
var enemies := EnemyStore.new()
var projectiles := ProjectileStore.new()
var gates: GateStore
var soldier_grid: ColumnGrid
var enemy_grid: ColumnGrid

var phase: int = 0
var step_index: int = 0
var squad_x: float = 0.0
var prev_squad_x: float = 0.0
var scroll_distance: float = 0.0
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
var pending_spawns: int = 0
var spawn_timer: float = 0.0
var batches_spawned: int = 0
## Seconds until the next gate row is due, rows generated so far (the budget index), and rows
## due but waiting for room in the GateStore.
var gate_timer: float = 0.0
var gate_rows_spawned: int = 0
var pending_gate_rows: int = 0
var filler_cursor: int = 0
## Per enemy grid cell, the largest z of a living enemy in that cell or an earlier band of its
## column (WeaponSim scratch, rebuilt each step).
var column_front := PackedFloat32Array()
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
## Per projectile, the growth gate its path reaches this step or -1 (ProjectileSim scratch).
var projectile_gate := PackedInt32Array()
## Per projectile, the z the projectile has reached when it first touches that enemy
## (ProjectileSim scratch). The larger z is met first; the gate comparison uses the same scale.
var projectile_entry := PackedFloat32Array()
## Growth gates that can still eat bullets this step, as GateStore indices (ProjectileSim scratch).
var eating_gates := PackedInt32Array()
var eating_count: int = 0

## WeaponSim volley scratch, one entry per (unit type, enemy grid column) cell. A cell is live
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
var enemy_radius := PackedFloat32Array()
var enemy_speed := PackedFloat32Array()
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
	rng = SimRng.new(p_config.run_seed)
	spawn_timer = battle.first_delay
	gate_timer = registry.gates.first_delay
	gates = GateStore.new(registry.gates.growth_steps)
	var z_from := battle.spawn_z - battle.aim_spread - 1.0
	var z_to := battle.despawn_z + 1.0
	soldier_grid = ColumnGrid.new(battle.lane_width, z_from, z_to, SoldierStore.CAPACITY)
	enemy_grid = ColumnGrid.new(battle.lane_width, z_from, z_to, EnemyStore.CAPACITY)
	column_front.resize(enemy_grid.columns * enemy_grid.bands)
	enemy_target.resize(EnemyStore.CAPACITY)
	enemy_stop_z.resize(EnemyStore.CAPACITY)
	projectile_target.resize(ProjectileStore.CAPACITY)
	projectile_gate.resize(ProjectileStore.CAPACITY)
	projectile_entry.resize(ProjectileStore.CAPACITY)
	projectile_to_z.resize(ProjectileStore.CAPACITY)
	projectile_cells.resize(ProjectileStore.CAPACITY * 4)
	eating_gates.resize(GateStore.CAPACITY)
	reserve_by_type.resize(registry.units.size())
	var volley_cells := registry.units.size() * enemy_grid.columns
	volley_stamp.resize(volley_cells)
	volley_shots.resize(volley_cells)
	volley_last.resize(volley_cells)
	_cache_definitions()


func half_lane() -> float:
	return battle.lane_width * 0.5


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
		max_unit_radius = maxf(max_unit_radius, def.radius)
		max_projectile_radius = maxf(max_projectile_radius, def.projectile_radius)
	for def in registry.enemies:
		enemy_radius.append(def.radius)
		enemy_speed.append(def.speed)
		enemy_step.append((def.speed + battle.scroll_speed) * DT)
		enemy_melee_dps.append(def.melee_dps)
		enemy_armor.append(def.armor)
		max_enemy_radius = maxf(max_enemy_radius, def.radius)
		max_enemy_step = maxf(max_enemy_step, (def.speed + battle.scroll_speed) * DT)
