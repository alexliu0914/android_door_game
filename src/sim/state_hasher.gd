class_name StateHasher
extends RefCounted
## state_hash() for determinism tests (ARCHITECTURE.md 4.8): SHA-256 over every value that can
## affect a later step. Only the live part [0, count) of each store is hashed.


static func hash_state(s: SimState) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(_ints(s).to_byte_array())
	ctx.update(_floats(s).to_byte_array())
	_update_store(ctx, s.soldiers.arrays(), s.soldiers.count)
	_update_store(ctx, s.enemies.arrays(), s.enemies.count)
	_update_store(ctx, s.projectiles.arrays(), s.projectiles.count)
	_update_gates(ctx, s)
	_update_store(ctx, s.crates.arrays(), s.crates.count)
	_update_store(ctx, s.hazards.arrays(), s.hazards.count)
	ctx.update(_boss_floats(s).to_byte_array())
	# 63 bits, so the value is a non-negative GDScript int that survives a JSON round trip as text.
	return ctx.finish().decode_s64(0) & 0x7FFFFFFFFFFFFFFF


static func _ints(s: SimState) -> PackedInt64Array:
	var ints := PackedInt64Array(
		[
			s.phase,
			s.step_index,
			int(s.formation_dirty),
			s.pending_spawns,
			s.waves_spawned,
			s.rows_scheduled,
			s.crates_scheduled,
			s.pending_crates,
			s.weapon_tier,
			s.weapons_offered,
			s.early_weapons,
			s.spikes_scheduled,
			s.pending_spikes,
			int(s.boss_active),
			s.boss_phase,
			s.boss_state,
			s.boss_attack_phase,
			s.boss_attacks,
			s.boss_move,
			s.boss_attack_kind,
			s.boss_debug_attack,
			int(s.boss_debug_hold),
			int(s.boss_started),
			s.boss_expected_loss,
			int(s.boss_dodgeable),
			int(s.boss_smash_ready),
			s.boss_alerts,
			s.combo,
			s.best_combo,
			s.peak_soldiers,
			s.filler_cursor,
			s.kills,
			s.shots_fired,
			s.enemies_spawned,
			s.enemies_escaped,
			s.projectile_overflow,
			int(s.invincible),
		]
	)
	ints.append_array(_refill_ints(s))
	for n in s.reserve_by_type:
		ints.append(n)
	for stream in SimRng.STREAM_COUNT:
		ints.append(s.rng.stream_state(stream))
	return ints


## The boss-fight refill and the one emergency reinforcement (P4-A5, BossRefill).
static func _refill_ints(s: SimState) -> PackedInt64Array:
	return PackedInt64Array(
		[
			s.boss_refill_wait,
			int(s.boss_rescue_used),
			s.boss_rescue_size,
			int(s.front_wiped),
			int(s.boss_refill_stopped),
			int(s.boss_attack_full),
		]
	)


static func _floats(s: SimState) -> PackedFloat64Array:
	return PackedFloat64Array(
		[
			s.squad_x,
			s.scroll_distance,
			s.scroll_speed,
			s.level_time,
			s.combo_timer,
			s.atk_bonus,
			s.spd_bonus,
			s.range_bonus,
			s.buff_atk,
			s.buff_atk_left,
			s.buff_spd,
			s.buff_spd_left,
			s.barrel_lead,
			s.spike_lead,
		]
	)


static func _boss_floats(s: SimState) -> PackedFloat64Array:
	return PackedFloat64Array(
		[
			s.boss_hp,
			s.boss_max_hp,
			s.boss_x,
			s.boss_z,
			s.boss_prev_x,
			s.boss_prev_z,
			s.boss_timer,
			s.boss_target_x,
			s.boss_time,
			s.boss_strip,
			s.boss_move_timer,
			s.boss_goal_x,
			s.boss_goal_z,
			s.boss_vx,
			s.boss_gap,
			s.boss_target_z,
			s.boss_hit_ratio,
			s.boss_warn_total,
			s.boss_from_x,
			s.boss_from_z,
			s.boss_jump_t,
			s.boss_track_off,
			s.boss_retarget,
			s.boss_warn_squad_x,
			s.boss_debug_aim,
			s.boss_refill_credit,
		]
	)


static func _update_store(ctx: HashingContext, arrays: Array, count: int) -> void:
	ctx.update(PackedInt64Array([count]).to_byte_array())
	if count == 0:
		return
	for array: Variant in arrays:
		if array is PackedFloat32Array:
			ctx.update((array as PackedFloat32Array).slice(0, count).to_byte_array())
		else:
			ctx.update((array as PackedInt32Array).slice(0, count).to_byte_array())


## Rows made, rows waiting and the gate store. Hashed in every mode; STRESS simply has no gate rows.
static func _update_gates(ctx: HashingContext, s: SimState) -> void:
	ctx.update(PackedInt64Array([s.gate_rows_spawned, s.pending_gate_rows]).to_byte_array())
	_update_store(ctx, s.gates.arrays(), s.gates.count)
