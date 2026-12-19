class_name LevelDirector
extends RefCounted
## Step 1 (ARCHITECTURE.md 4.10): runs the level's clock and releases what its schedule says is
## due: waves of enemies, and the gate rows, barrel rows and spike traps of the run's encounter
## schedule (EncounterSchedule, D24). When the clock reaches the level's
## duration (or the debug menu skips ahead) the world stops scrolling and the boss fight begins.
## BATTLE mode only; STRESS keeps its own constant load.


static func run(s: SimState, input: SimInput) -> void:
	s.pending_spawns += maxi(input.spawn_enemies, 0)
	if input.army_field >= 0:
		ArmyOps.debug_set(s, input.army_field, maxi(input.army_reserve, 0))
	if s.config.mode == RunConfig.Mode.BATTLE and s.phase == SimWorld.Phase.RUNNING:
		if input.skip_to_boss:
			start_boss(s)
		else:
			_advance_schedule(s, input)
	SpawnerSim.flush(s)
	GateRowSim.flush(s)
	CrateSim.flush(s)
	HazardSim.flush(s)


static func _advance_schedule(s: SimState, input: SimInput) -> void:
	var level := s.level
	s.level_time += SimState.DT
	while s.waves_spawned < level.wave_count and level.wave_time(s.waves_spawned) <= s.level_time:
		s.pending_spawns += level.wave_size(s.registry.enemies[level.wave_enemy].hp)
		s.waves_spawned += 1
	var times := s.schedule_time
	while s.schedule_next < times.size() and times[s.schedule_next] <= s.level_time:
		_release(s, s.schedule_kind[s.schedule_next], times[s.schedule_next])
		s.schedule_next += 1
	if input.spawn_gate_row:
		s.pending_gate_rows += 1
	if s.level_time >= level.duration:
		start_boss(s)


## Hands one due schedule entry to its system. Barrel rows and spike traps due before the start
## (or overdue for room) are placed further along the lane by how late they are.
static func _release(s: SimState, kind: int, due: float) -> void:
	match kind:
		EncounterSchedule.Kind.GATE:
			s.pending_gate_rows += 1
			s.rows_scheduled += 1
		EncounterSchedule.Kind.BARREL:
			if s.pending_crates == 0:
				s.barrel_lead = s.level_time - due
			s.pending_crates += 1
			s.crates_scheduled += 1
		EncounterSchedule.Kind.SPIKE:
			if s.pending_spikes == 0:
				s.spike_lead = s.level_time - due
			s.pending_spikes += 1
			s.spikes_scheduled += 1


## The run-up is over: no more scrolling, gates or waves; the boss takes the field.
static func start_boss(s: SimState) -> void:
	s.phase = SimWorld.Phase.BOSS
	s.boss_started = true
	s.level_time = maxf(s.level_time, s.level.duration)
	s.set_scroll_speed(0.0)
	s.pending_gate_rows = 0
	s.pending_crates = 0
	var g := s.gates
	while g.count > 0:
		g.remove(g.count - 1)
	var c := s.crates
	while c.count > 0:
		c.remove(c.count - 1)
	s.pending_spikes = 0
	while s.hazards.count > 0:
		s.hazards.remove(s.hazards.count - 1)
	BossSim.spawn(s)
