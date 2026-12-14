class_name CleanupSim
extends RefCounted
## Step 8: removes enemies and soldiers at 0 hp with an event each, then checks for defeat.


static func run(s: SimState) -> void:
	var e := s.enemies
	var i := e.count - 1
	while i >= 0:
		if e.hp[i] <= 0.0:
			s.events.push(
				SimEventBuffer.Kind.ENEMY_KILLED, e.pos_x[i], e.pos_z[i], 0.0, e.type_id[i]
			)
			s.kills += 1
			e.remove(i)
		i -= 1
	var so := s.soldiers
	i = so.count - 1
	while i >= 0:
		if so.hp[i] <= 0.0:
			s.events.push(
				SimEventBuffer.Kind.SOLDIER_KILLED, so.pos_x[i], so.pos_z[i], 0.0, so.type_id[i]
			)
			so.remove(i)
		i -= 1
	# The reserve does not refill the field until P2-5, but it still counts as alive.
	if so.count == 0 and s.reserve == 0:
		s.phase = SimWorld.Phase.LOST
		s.events.push(SimEventBuffer.Kind.RUN_ENDED, s.squad_x, 0.0, 0.0, SimWorld.Phase.LOST)
