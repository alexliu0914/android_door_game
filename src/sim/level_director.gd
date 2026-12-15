class_name LevelDirector
extends RefCounted
## Step 1 (ARCHITECTURE.md 4.10): runs the level's clock and releases what its schedule says is
## due: waves of enemies, gate rows and supply crates. When the clock reaches the level's
## duration (or the debug menu skips ahead) the world stops scrolling and the boss fight begins.
## BATTLE mode only; STRESS keeps its own constant load.


static func run(s: SimState, input: SimInput) -> void:
	s.pending_spawns += maxi(input.spawn_enemies, 0)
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
	while s.rows_scheduled < level.row_count and level.row_time(s.rows_scheduled) <= s.level_time:
		s.pending_gate_rows += 1
		s.rows_scheduled += 1
	while (
		s.crates_scheduled < level.barrel_count
		and level.barrel_time(s.crates_scheduled) <= s.level_time
	):
		if s.pending_crates == 0:
			s.barrel_lead = s.level_time - level.barrel_time(s.crates_scheduled)
		s.pending_crates += 1
		s.crates_scheduled += 1
	while (
		s.spikes_scheduled < level.spike_count
		and level.spike_time(s.spikes_scheduled) <= s.level_time
	):
		if s.pending_spikes == 0:
			s.spike_lead = s.level_time - level.spike_time(s.spikes_scheduled)
		s.pending_spikes += 1
		s.spikes_scheduled += 1
	if input.spawn_gate_row:
		s.pending_gate_rows += 1
	if s.level_time >= level.duration:
		start_boss(s)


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
