class_name HazardSim
extends RefCounted
## Step 7'': spike traps (P3-16, D23, ARCHITECTURE.md 4.11). Places the traps the schedule
## released, moves them with the scroll, fells soldiers touching spikes that are out, and removes
## traps past despawn_z. Spikes never stop bullets.

const GATE := SimRng.Stream.GATE


static func run(s: SimState) -> void:
	var h := s.hazards
	var dz := s.scroll_speed * SimState.DT
	var i := h.count - 1
	# Backwards, so a swap-remove never moves a trap that is still to be checked.
	while i >= 0:
		h.prev_z[i] = h.z[i]
		h.z[i] += dz
		if h.z[i] > s.battle.despawn_z:
			h.remove(i)
		elif not s.invincible and is_out(s, i):
			_impale(s, i)
		i -= 1


static func flush(s: SimState) -> void:
	while s.pending_spikes > 0 and s.hazards.count < HazardStore.CAPACITY:
		_spawn(s)
		s.pending_spikes -= 1
		s.spike_lead = 0.0


## Whether trap i's spikes are out now: always for a static trap, else for the first on_fraction of
## each cycle.
static func is_out(s: SimState, i: int) -> bool:
	var h := s.hazards
	var period := h.period[i]
	if period <= 0.0:
		return true
	var t := fposmod(s.step_index * SimState.DT + h.phase[i], period)
	return t < period * s.registry.obstacles.spike_on_fraction


static func _impale(s: SimState, i: int) -> void:
	var h := s.hazards
	var so := s.soldiers
	var half_depth := s.registry.obstacles.spike_depth * 0.5
	var z0 := h.z[i] - half_depth
	var z1 := h.z[i] + half_depth
	if z1 < -s.max_unit_radius:
		return
	var felled := 0
	for j in so.count:
		var r := s.unit_radius[so.type_id[j]]
		var sx := so.pos_x[j]
		var sz := so.pos_z[j]
		if (
			sx + r > h.x_min[i]
			and sx - r < h.x_max[i]
			and sz + r > z0
			and sz - r < z1
			and so.touch_trap(j, s.step_index)
		):
			so.hp[j] = 0.0
			felled += 1
	if felled > 0:
		var x := (h.x_min[i] + h.x_max[i]) * 0.5
		s.events.push(SimEventBuffer.Kind.SPIKE_HIT, x, h.z[i], felled, 0)


static func _spawn(s: SimState) -> void:
	var o := s.registry.obstacles
	var width := s.rng.range_float(GATE, o.spike_width_min, o.spike_width_max)
	var x0 := s.rng.range_float(GATE, -s.half_lane(), s.half_lane() - width)
	var is_static := s.rng.next_float(GATE) < o.spike_static_chance
	var period := 0.0 if is_static else o.spike_period
	var phase := s.rng.range_float(GATE, 0.0, o.spike_period)
	var z := s.battle.spawn_z + s.scroll_speed * s.spike_lead
	s.hazards.add(x0, x0 + width, z, period, phase)
