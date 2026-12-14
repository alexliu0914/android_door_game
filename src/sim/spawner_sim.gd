class_name SpawnerSim
extends RefCounted
## Step 1 in P1: a fixed-rhythm stand-in for LevelDirector (P3-2). Every spawn goes through
## pending_spawns, so spawns refused by a full EnemyStore wait instead of vanishing.


static func run(s: SimState, input: SimInput) -> void:
	s.pending_spawns += maxi(input.spawn_enemies, 0)
	if s.config.mode == RunConfig.Mode.BATTLE:
		s.spawn_timer -= SimState.DT
		while s.spawn_timer <= 0.0:
			s.pending_spawns += batch_size(s.battle, s.batches_spawned)
			s.batches_spawned += 1
			s.spawn_timer += s.battle.spawn_interval
	flush(s)


static func batch_size(b: BattleDef, index: int) -> int:
	return mini(b.max_batch, b.batch_size + (index / b.batch_growth_every) * b.batch_growth)


static func flush(s: SimState) -> void:
	while s.pending_spawns > 0 and s.enemies.count < EnemyStore.CAPACITY:
		_spawn_one(s)
		s.pending_spawns -= 1


static func _spawn_one(s: SimState) -> void:
	var b := s.battle
	var type := b.spawn_enemy
	var limit := s.half_lane() - s.enemy_radius[type]
	var hp := s.registry.enemies[type].hp
	var x: float
	var z: float
	if s.config.mode == RunConfig.Mode.STRESS:
		# Spread over the whole visible lane so the scenario starts with fights at every range.
		x = s.rng.range_float(SimRng.Stream.SPAWN, -limit, limit)
		z = s.rng.range_float(SimRng.Stream.SPAWN, b.spawn_z, 0.0)
		hp *= b.stress_enemy_hp_scale
	else:
		var offset := s.rng.range_float(SimRng.Stream.SPAWN, -b.aim_spread, b.aim_spread)
		x = clampf(s.squad_x + offset, -limit, limit)
		z = b.spawn_z - s.rng.range_float(SimRng.Stream.SPAWN, 0.0, b.aim_spread)
	s.enemies.add(type, x, z, hp)
	s.enemies_spawned += 1
