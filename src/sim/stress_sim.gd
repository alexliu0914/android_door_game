class_name StressSim
extends RefCounted
## After step 8, STRESS mode only: tops enemies and projectiles back up to the targets in
## battle.json, so the load stays constant while it is being measured.


static func run(s: SimState) -> void:
	var b := s.battle
	s.pending_spawns = maxi(s.pending_spawns, b.stress_enemies - s.enemies.count)
	SpawnerSim.flush(s)
	var so := s.soldiers
	if so.count == 0:
		return
	while s.projectiles.count < b.stress_projectiles:
		var i := s.filler_cursor % so.count
		s.filler_cursor += 1
		WeaponSim.emit_projectile(s, so.type_id[i], so.pos_x[i], so.pos_z[i])
