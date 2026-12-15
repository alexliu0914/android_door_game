class_name GreedyBot
extends Bot
## TEST_PLAN.md section 4 "greedy", the skilled player: dodges every warned boss charge, always
## heads for the most valuable gate of the next row (shooting it on the way if it grows or is
## sealed), lines up with the boss, and otherwise aims at the densest enemies.


func choose_x(world: SimWorld) -> float:
	var dodge := Bot.dodge_x(world)
	if not is_nan(dodge):
		return dodge
	var row := Bot.next_row(world)
	if not row.is_empty():
		var best := row[0]
		for i in row:
			if gate_value(world, i) > gate_value(world, best):
				best = i
		return _towards_gate(world, best)
	if world.boss.active:
		return world.boss.x
	return Bot.densest_x(world)


func _towards_gate(world: SimWorld, i: int) -> float:
	var x0 := world.gate_x_min[i]
	var x1 := world.gate_x_max[i]
	return Bot.squad_x_for_gate(world, (x0 + x1) * 0.5, x1 - x0)
