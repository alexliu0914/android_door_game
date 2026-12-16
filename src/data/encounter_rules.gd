class_name EncounterRules
extends RefCounted
## Checks of a level's seeded encounter rules (D24) that the schema cannot express: ranges the
## right way round, a schedule source that is not doubled, and room for the worst case, so every
## schedule EncounterSchedule can draw fits before the boss.


static func check(
	r: DataRegistry, level: LevelDef, path: String, errors: PackedStringArray
) -> void:
	var e := level.encounters
	if e == null:
		return
	var p := path + "encounters."
	if level.row_count + level.barrel_count + level.spike_count > 0:
		errors.append(p + "use either encounters or gate_rows/barrel_rows/spikes, not both")
	for pair: Array in [
		["gate_rows", e.gate_min, e.gate_max],
		["barrel_rows", e.barrel_min, e.barrel_max],
		["spikes", e.spike_min, e.spike_max],
		["gap", e.gap_min, e.gap_max],
	]:
		if pair[1] > pair[2]:
			errors.append(p + "%s: min must not exceed max" % pair[0])
	if e.barrel_min < 1:
		errors.append(p + "barrel_rows.min: the opening barrel row needs at least 1")
	if e.first_at - e.opening_barrel_at < e.barrel_gap:
		errors.append(p + "first_at: must come at least barrel_gap after opening_barrel_at")
	if r.battle == null or r.battle.scroll_speed <= 0.0:
		return
	var last_at := EncounterDef.deadline(r, level)
	# Worst case: the most rows, every gap at its largest floor.
	var gaps := maxi(e.gate_max + e.barrel_max - 2, 0)
	var least := e.first_at + gaps * maxf(e.min_gap, e.barrel_gap)
	if least > last_at:
		(
			errors
			. append(
				(
					p
					+ (
						"the most rows at their least gaps end at %.2f s, after the last entry at %.2f s"
						% [least, last_at]
					)
				)
			)
		)
	if e.spike_max > 0 and e.spike_after >= last_at:
		errors.append(p + "spike_after: must be before the last entry at %.2f s" % last_at)
