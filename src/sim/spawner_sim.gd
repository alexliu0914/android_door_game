class_name SpawnerSim
extends RefCounted
## Puts waiting enemies on the lane. Every spawn goes through pending_spawns, so spawns refused
## by a full EnemyStore wait instead of vanishing; where a waiting enemy appears and how many
## hit points it has are decided when it actually appears (ARCHITECTURE.md 4.3, 4.10).


static func flush(s: SimState) -> void:
	while s.pending_spawns > 0 and s.enemies.count < EnemyStore.CAPACITY:
		_spawn_one(s)
		s.pending_spawns -= 1


static func _spawn_one(s: SimState) -> void:
	var b := s.battle
	var x: float
	var z: float
	var type: int
	var hp: float
	if s.config.mode == RunConfig.Mode.STRESS:
		type = b.stress_enemy
		var limit := s.half_lane() - s.enemy_radius[type]
		# Spread over the whole visible lane so the scenario starts with fights at every range.
		x = s.rng.range_float(SimRng.Stream.SPAWN, -limit, limit)
		z = s.rng.range_float(SimRng.Stream.SPAWN, b.spawn_z, 0.0)
		hp = s.registry.enemies[type].hp * b.stress_enemy_hp_scale
	else:
		type = s.level.wave_enemy
		var limit := s.half_lane() - s.enemy_radius[type]
		var spread := s.level.wave_spread
		var offset := s.rng.range_float(SimRng.Stream.SPAWN, -spread, spread)
		x = clampf(s.squad_x + offset, -limit, limit)
		z = b.spawn_z - s.rng.range_float(SimRng.Stream.SPAWN, 0.0, b.spawn_depth)
		hp = s.registry.enemies[type].hp * s.hp_scale()
	s.enemies.add(type, x, z, hp)
	s.enemies_spawned += 1
