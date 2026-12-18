class_name LevelRules
extends RefCounted
## Cross-file rules of levels.json and bosses.json (ARCHITECTURE.md 5): unique ids, a schedule
## that fits before the boss, and boss phases that match their thresholds.


static func check(r: DataRegistry, errors: PackedStringArray) -> void:
	_check_ids(r, errors)
	_check_obstacles(r, errors)
	for i in r.bosses.size():
		_check_boss(r, i, errors)
	for i in r.levels.size():
		_check_level(r, i, errors)


static func _check_ids(r: DataRegistry, errors: PackedStringArray) -> void:
	var seen := {}
	for i in r.levels.size():
		if seen.has(r.levels[i].id):
			errors.append("levels.json: levels[%d].id: duplicate id '%s'" % [i, r.levels[i].id])
		seen[r.levels[i].id] = true
	seen.clear()
	for i in r.bosses.size():
		if seen.has(r.bosses[i].id):
			errors.append("bosses.json: bosses[%d].id: duplicate id '%s'" % [i, r.bosses[i].id])
		seen[r.bosses[i].id] = true


static func _check_boss(r: DataRegistry, i: int, errors: PackedStringArray) -> void:
	var boss := r.bosses[i]
	var path := "bosses.json: bosses[%d]." % i
	if boss.phase_count() != boss.phase_thresholds.size() + 1:
		errors.append(path + "phases: need one more phase than phase_thresholds")
	for k in range(1, boss.phase_thresholds.size()):
		if boss.phase_thresholds[k] >= boss.phase_thresholds[k - 1]:
			errors.append(path + "phase_thresholds: must be strictly decreasing")
	var b := r.battle
	if boss.charge_end_z >= b.despawn_z:
		errors.append(path + "charge_end_z: must lie before arena.despawn_z")
	if boss.width > b.lane_width:
		errors.append(path + "width: must fit the lane")
	_check_boss_moves(boss, path, errors)


## P4-A blocks: one entry per phase, ranges in order, and a retreat no closer than near_gap.
static func _check_boss_moves(boss: BossDef, path: String, errors: PackedStringArray) -> void:
	if boss.has_motion:
		if boss.approach_speed.size() != boss.phase_count():
			errors.append(path + "motion.phases: need one entry per phase")
		for pair: Array in [
			["step", boss.step_min, boss.step_max],
			["retreat", boss.retreat_min, boss.retreat_max],
			["hold", boss.hold_min, boss.hold_max],
		]:
			if pair[1] > pair[2]:
				errors.append(path + "motion.%s_min: must not exceed %s_max" % [pair[0], pair[0]])
		if boss.retreat_min < boss.near_gap:
			errors.append(path + "motion.retreat_min: must not be closer than near_gap")
	if boss.has_jump and boss.jump_radius.size() != boss.phase_count():
		errors.append(path + "jump.phases: need one entry per phase")
	if boss.has_smash and boss.smash_width.size() != boss.phase_count():
		errors.append(path + "smash.phases: need one entry per phase")
	if not boss.choice_weights.is_empty() and boss.choice_weights.size() != boss.phase_count():
		errors.append(path + "choice: need one entry per phase")
	for weights: PackedFloat32Array in boss.choice_weights:
		if weights[0] <= 0.0:
			# The charge is the fallback when nothing else may come, so it must be drawable.
			errors.append(path + "choice.charge: must be above 0")


static func _check_level(r: DataRegistry, i: int, errors: PackedStringArray) -> void:
	var level := r.levels[i]
	var path := "levels.json: levels[%d]." % i
	if level.wave_count > 0 and level.wave_first_at >= level.duration:
		errors.append(path + "waves.first_at: must be before duration")
	_check_wave_size(r, level, path, errors)
	for k in range(1, level.growth_power_at_seconds.size()):
		if level.growth_power_at_seconds[k] <= level.growth_power_at_seconds[k - 1]:
			errors.append(path + "growth_power: points must be in increasing time")
	EncounterRules.check(r, level, path, errors)
	var b := r.battle
	if level.barrel_count > 0 and level.barrel_first_at >= level.duration:
		errors.append(path + "barrel_rows.first_at: must be before duration")
	if b.scroll_speed <= 0.0:
		return
	# Rows and barrels must reach the squad before the boss stops the world and clears the lane:
	# one still on its way would vanish unseen.
	var travel: float = -b.spawn_z / b.scroll_speed
	# The boss clears the lane at `duration`: a row must have crossed the squad's front by then,
	# its depth included, or one the player shot up vanishes without paying out.
	var speed: float = b.scroll_speed
	if level.row_count > 0 and r.gates != null:
		var gate_last := level.row_time(level.row_count - 1) + travel
		_check_arrival(gate_last + r.gates.row_depth / speed, level, path + "gate_rows", errors)
	if r.obstacles != null:
		if level.barrel_count > 0:
			var last := level.barrel_time(level.barrel_count - 1) + travel
			_check_arrival(last + r.obstacles.depth / speed, level, path + "barrel_rows", errors)
		if level.spike_count > 0:
			var spike_last := level.spike_time(level.spike_count - 1) + travel
			var spike_cross := spike_last + r.obstacles.spike_depth / speed
			_check_arrival(spike_cross, level, path + "spikes", errors)
	_check_spacing(r, level, path, errors)


static func _check_arrival(
	arrival: float, level: LevelDef, field: String, errors: PackedStringArray
) -> void:
	if arrival > level.duration:
		errors.append(
			field + ": the last row has crossed the squad only at %.2f s, after duration" % arrival
		)


## Gate rows, barrel rows and spike traps all enter at spawn_z and scroll at one speed: two due
## within an obstacle's depth of each other lie on top of one another all the way to the squad.
static func _check_spacing(
	r: DataRegistry, level: LevelDef, path: String, errors: PackedStringArray
) -> void:
	if r.obstacles == null:
		return
	var gap := maxf(r.obstacles.depth, r.obstacles.spike_depth) / r.battle.scroll_speed
	var rows := PackedFloat32Array()
	for k in level.row_count:
		rows.append(level.row_time(k))
	var barrels := PackedFloat32Array()
	for k in level.barrel_count:
		barrels.append(level.barrel_time(k))
	var spikes := PackedFloat32Array()
	for k in level.spike_count:
		spikes.append(level.spike_time(k))
	_check_apart(barrels, rows, gap, path + "barrel_rows: row", "gate row", errors)
	_check_apart(spikes, rows, gap, path + "spikes: trap", "gate row", errors)
	_check_apart(spikes, barrels, gap, path + "spikes: trap", "barrel row", errors)


## Reports the first of `times` that is less than `gap` seconds from one of `others`.
static func _check_apart(
	times: PackedFloat32Array,
	others: PackedFloat32Array,
	gap: float,
	subject: String,
	other_name: String,
	errors: PackedStringArray
) -> void:
	for k in times.size():
		for j in others.size():
			if absf(times[k] - others[j]) < gap:
				var where := (
					"%s %d enters at %.1f s, on top of %s %d"
					% [subject, k, times[k], other_name, j]
				)
				errors.append("%s; keep them %.2f s apart" % [where, gap])
				return


## reference_power x ttk / enemy hp is rounded to whole enemies; a quotient near .5 makes the
## wave size jump by one enemy on the slightest change of any of the three, so it is refused.
static func _check_wave_size(
	r: DataRegistry, level: LevelDef, path: String, errors: PackedStringArray
) -> void:
	if level.wave_count <= 0 or level.wave_enemy < 0:
		return
	var raw := level.reference_power * level.wave_ttk / r.enemies[level.wave_enemy].hp
	if absf(raw - floorf(raw) - 0.5) < 0.05:
		var problem := (
			"the wave size %.2f sits on a rounding edge; move it at least 0.05 away" % raw
		)
		errors.append(path + "waves.ttk: " + problem)


static func _check_obstacles(r: DataRegistry, errors: PackedStringArray) -> void:
	var o := r.obstacles
	if o == null:
		return
	if o.spike_width_min > o.spike_width_max:
		errors.append("obstacles.json: spikes.width_min: must be <= spikes.width_max")
	if o.spike_width_max > r.battle.lane_width:
		errors.append("obstacles.json: spikes.width_max: must fit the lane")
	if o.row_min > o.row_max:
		errors.append("obstacles.json: barrels.row_min: must be <= barrels.row_max")
	if o.barrel_width(r.battle.lane_width, o.row_max) <= 0.0:
		errors.append("obstacles.json: barrels.gap: leaves no room for a barrel in the widest row")
	var total := 0.0
	for w in o.reward_weight:
		total += w
	if (o.reward_chance > 0.0 or o.early_rows > 0) and total <= 0.0:
		errors.append("obstacles.json: barrels.rewards: rewards need a weight above 0")
	# An early barrel past early_weapon_max draws among the other kinds; with none it would be an
	# empty barrel in a row that promises rewards.
	if o.early_rows > 0 and total - o.reward_weight[CrateReward.Kind.WEAPON] <= 0.0:
		errors.append("obstacles.json: barrels.rewards: early rows need a reward besides weapon")
