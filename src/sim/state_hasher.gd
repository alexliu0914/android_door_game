class_name StateHasher
extends RefCounted
## state_hash() for determinism tests (ARCHITECTURE.md 4.8): SHA-256 over every value that can
## affect a later step. Only the live part [0, count) of each store is hashed.


static func hash_state(s: SimState) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var ints := PackedInt64Array(
		[
			s.phase,
			s.step_index,
			int(s.formation_dirty),
			s.pending_spawns,
			s.batches_spawned,
			s.filler_cursor,
			s.kills,
			s.shots_fired,
			s.enemies_spawned,
			s.enemies_escaped,
			s.projectile_overflow,
			int(s.invincible),
		]
	)
	for n in s.reserve_by_type:
		ints.append(n)
	for stream in SimRng.STREAM_COUNT:
		ints.append(s.rng.stream_state(stream))
	ctx.update(ints.to_byte_array())
	ctx.update(
		(
			PackedFloat64Array(
				[
					s.squad_x,
					s.scroll_distance,
					s.spawn_timer,
					s.atk_bonus,
					s.spd_bonus,
					s.range_bonus
				]
			)
			. to_byte_array()
		)
	)
	_update_store(ctx, s.soldiers.arrays(), s.soldiers.count)
	_update_store(ctx, s.enemies.arrays(), s.enemies.count)
	_update_store(ctx, s.projectiles.arrays(), s.projectiles.count)
	if s.config.mode == RunConfig.Mode.BATTLE:
		_update_gates(ctx, s)
	# 63 bits, so the value is a non-negative GDScript int that survives a JSON round trip as text.
	return ctx.finish().decode_s64(0) & 0x7FFFFFFFFFFFFFFF


static func _update_store(ctx: HashingContext, arrays: Array, count: int) -> void:
	ctx.update(PackedInt64Array([count]).to_byte_array())
	if count == 0:
		return
	for array: Variant in arrays:
		if array is PackedFloat32Array:
			ctx.update((array as PackedFloat32Array).slice(0, count).to_byte_array())
		else:
			ctx.update((array as PackedInt32Array).slice(0, count).to_byte_array())


## Row timer, rows made, the gate store and its ladder. STRESS has no gate rows, so it skips
## this block and keeps the baseline hash it had before gates existed.
static func _update_gates(ctx: HashingContext, s: SimState) -> void:
	ctx.update(PackedInt64Array([s.gate_rows_spawned, s.pending_gate_rows]).to_byte_array())
	ctx.update(PackedFloat64Array([s.gate_timer]).to_byte_array())
	_update_store(ctx, s.gates.arrays(), s.gates.count)
	if s.gates.count > 0:
		ctx.update(s.gates.ladder.slice(0, s.gates.count * s.gates.ladder_max).to_byte_array())
