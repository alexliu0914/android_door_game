class_name EncounterSchedule
extends RefCounted
## When gate rows, barrel rows and spike traps enter the lane (D24, ARCHITECTURE.md 4.12): either
## drawn once per run from the level's encounter rules on the SCHEDULE stream, or the fixed
## intervals of gate_rows/barrel_rows/spikes. Either way one list sorted by time, which
## LevelDirector releases as the level clock passes each entry.

enum Kind { GATE, BARREL, SPIKE }

const SCHEDULE := SimRng.Stream.SCHEDULE


## Fills times and kinds with the run's schedule for `level`.
static func build(
	r: DataRegistry,
	level: LevelDef,
	rng: SimRng,
	times: PackedFloat32Array,
	kinds: PackedInt32Array
) -> void:
	if level.encounters != null:
		draw(level.encounters, EncounterDef.deadline(r, level), rng, times, kinds)
	else:
		fixed(level, times, kinds)


## A seeded schedule: rows in a weighted random order with runs of one kind up to max_run, gaps
## drawn within the rules and stretched so the last row enters at `last_at`, then spike traps in
## the middle of long enough gaps.
static func draw(
	rules: EncounterDef,
	last_at: float,
	rng: SimRng,
	times: PackedFloat32Array,
	kinds: PackedInt32Array
) -> void:
	var gates := rng.range_int(SCHEDULE, rules.gate_min, rules.gate_max)
	var barrels := rng.range_int(SCHEDULE, rules.barrel_min, rules.barrel_max)
	var spikes := rng.range_int(SCHEDULE, rules.spike_min, rules.spike_max)
	var opening := clampi(rules.opening_barrels, 1, maxi(barrels, 1))
	var order := _order(rules, rng, gates, maxi(barrels - opening, 0), opening)
	var row_times := _row_times(rules, rng, order, last_at)
	var spike_times := _spike_times(rules, rng, row_times, spikes)
	_merge(row_times, order, spike_times, times, kinds)


## Kinds of the rows in order: the opening barrel rows, then the rest drawn by remaining count,
## among the kinds that keep the run under max_run and still let the rows left be split into runs
## no longer than max_run (else a long tail of one kind is left at the end).
static func _order(
	rules: EncounterDef, rng: SimRng, gates: int, barrels: int, opening: int
) -> PackedInt32Array:
	var order := PackedInt32Array()
	for k in opening:
		order.append(Kind.BARREL)
	var left := PackedInt32Array([gates, barrels])
	# The opening rows count towards the barrel run only up to max_run.
	var run := mini(opening, rules.max_run)
	while left[0] + left[1] > 0:
		var last := order[order.size() - 1]
		var ok := PackedInt32Array()
		for kind in 2:
			if _can_take(rules, left, last, run, kind):
				ok.append(kind)
		if ok.is_empty():
			ok.append(Kind.GATE if left[0] > 0 else Kind.BARREL)
		var kind := ok[0]
		if ok.size() == 2:
			var roll := rng.next_float(SCHEDULE) * float(left[0] + left[1])
			kind = Kind.GATE if roll < float(left[0]) else Kind.BARREL
		left[kind] -= 1
		run = run + 1 if kind == last else 1
		order.append(kind)
	return order


static func _can_take(
	rules: EncounterDef, left: PackedInt32Array, last: int, run: int, kind: int
) -> bool:
	if left[kind] <= 0 or (kind == last and run >= rules.max_run):
		return false
	var after := left.duplicate()
	after[kind] -= 1
	var run_after := run + 1 if kind == last else 1
	var other := 1 - kind
	# Rows of `kind` left fit around the other kind's rows, the current run counting against them.
	var room_same := rules.max_run * (after[other] + 1) - run_after
	var room_other := rules.max_run * (after[kind] + 1)
	return after[kind] <= room_same and after[other] <= room_other


## Entry times of the rows: the opening one at opening_barrel_at, the next at first_at, then gaps
## of their least length (barrel_gap after a barrel row, gate_gap between two gate rows, else
## min_gap) plus a share of the time
## left over, shared in proportion to raw draws that density makes longer early and shorter late.
static func _row_times(
	rules: EncounterDef, rng: SimRng, order: PackedInt32Array, last_at: float
) -> PackedFloat32Array:
	var n := order.size()
	var out := PackedFloat32Array([rules.opening_barrel_at])
	if n < 2:
		return out
	var floors := PackedFloat32Array()
	var raws := PackedFloat32Array()
	var floor_sum := 0.0
	var raw_sum := 0.0
	for i in range(2, n):
		var f := _least_gap(rules, order[i - 1], order[i])
		var along := float(i - 2) / float(maxi(n - 3, 1))
		var raw := rng.range_float(SCHEDULE, rules.gap_min, rules.gap_max)
		raw *= lerpf(rules.density_start, rules.density_end, along)
		floors.append(f)
		raws.append(raw)
		floor_sum += f
		raw_sum += raw
	var spare := maxf(last_at - rules.first_at - floor_sum, 0.0)
	var t := rules.first_at
	out.append(t)
	for k in floors.size():
		t += floors[k] + (raws[k] / raw_sum * spare if raw_sum > 0.0 else 0.0)
		out.append(t)
	return out


static func _least_gap(rules: EncounterDef, before: int, after: int) -> float:
	if before == Kind.BARREL:
		return rules.barrel_gap
	if before == Kind.GATE and after == Kind.GATE:
		return rules.gate_gap
	return rules.min_gap


## Up to `count` spike traps, each in the middle of a different gap that starts after spike_after
## and is at least twice hazard_gap long, drawn without repeats.
static func _spike_times(
	rules: EncounterDef, rng: SimRng, row_times: PackedFloat32Array, count: int
) -> PackedFloat32Array:
	var slots := PackedFloat32Array()
	for i in range(1, row_times.size() - 1):
		var mid := (row_times[i] + row_times[i + 1]) * 0.5
		var long_enough := row_times[i + 1] - row_times[i] >= 2.0 * rules.hazard_gap
		if mid >= rules.spike_after and long_enough:
			slots.append(mid)
	var out := PackedFloat32Array()
	var taken := 0
	while taken < count and taken < slots.size():
		var j := rng.range_int(SCHEDULE, taken, slots.size() - 1)
		var pick := slots[j]
		slots[j] = slots[taken]
		slots[taken] = pick
		out.append(pick)
		taken += 1
	out.sort()
	return out


static func _merge(
	row_times: PackedFloat32Array,
	order: PackedInt32Array,
	spike_times: PackedFloat32Array,
	times: PackedFloat32Array,
	kinds: PackedInt32Array
) -> void:
	times.clear()
	kinds.clear()
	var s := 0
	for i in row_times.size():
		while s < spike_times.size() and spike_times[s] < row_times[i]:
			times.append(spike_times[s])
			kinds.append(Kind.SPIKE)
			s += 1
		times.append(row_times[i])
		kinds.append(order[i])
	while s < spike_times.size():
		times.append(spike_times[s])
		kinds.append(Kind.SPIKE)
		s += 1


## The fixed intervals as one list; entries due at the same time keep the old release order
## (gates, then barrels, then spikes).
static func fixed(level: LevelDef, times: PackedFloat32Array, kinds: PackedInt32Array) -> void:
	times.clear()
	kinds.clear()
	var next := PackedInt32Array([0, 0, 0])
	var counts := PackedInt32Array([level.row_count, level.barrel_count, level.spike_count])
	while true:
		var best := -1
		var best_time := INF
		for kind in 3:
			if next[kind] < counts[kind]:
				var t := _fixed_time(level, kind, next[kind])
				if t < best_time:
					best_time = t
					best = kind
		if best < 0:
			return
		times.append(best_time)
		kinds.append(best)
		next[best] += 1


static func _fixed_time(level: LevelDef, kind: int, k: int) -> float:
	match kind:
		Kind.GATE:
			return level.row_time(k)
		Kind.BARREL:
			return level.barrel_time(k)
	return level.spike_time(k)
