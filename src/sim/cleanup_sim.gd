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
			_replace_or_remove(s, i)
		i -= 1
	if so.count == 0 and ArmyOps.reserve_total(s) == 0:
		s.phase = SimWorld.Phase.LOST
		s.events.push(SimEventBuffer.Kind.RUN_ENDED, s.squad_x, 0.0, 0.0, SimWorld.Phase.LOST)


## A fallen soldier is replaced where it stood by one from the reserve, so a same-type refill
## moves nobody; a different type has to find its row, so the formation is re-laid out.
static func _replace_or_remove(s: SimState, i: int) -> void:
	var so := s.soldiers
	var type := ArmyOps.take_refill(s, so.type_id[i])
	if type < 0:
		so.remove(i)
		s.formation_dirty = true
		return
	if type != so.type_id[i]:
		so.type_id[i] = type
		s.formation_dirty = true
	so.hp[i] = s.registry.units[type].hp
	so.fire_timer[i] = 0.0
