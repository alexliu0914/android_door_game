class_name GreedyBot
extends Bot
## TEST_PLAN.md section 4 "greedy", the skilled player: dodges every warned boss charge and jump
## the moment it is shown, breaks through the best barrel of the next row (or slips through a gap),
## heads for the gate of the next row worth most once shot up as far as there is time for, follows
## the boss as it strafes, and otherwise aims at the densest enemies. Keeps clear of spike traps
## (Bot.decide).

var _fill := FillWatch.new()


func choose_x(world: SimWorld) -> float:
	_fill.observe(world)
	var dodge := dodge_x(world)
	if not is_nan(dodge):
		return dodge
	var pick := func(row: PackedInt32Array) -> int: return BotLane.best_barrel(world, row)
	var through := BotLane.through_barrels(world, pick)
	if not is_nan(through):
		return through
	var row := Bot.next_row(world)
	if not row.is_empty():
		var best := row[0]
		var best_value := -INF
		for i in row:
			var reach := BotLane.reachable_value(world, registry, i, _fill.rate_of(world, i))
			var v := gate_value(world, i, reach)
			if v > best_value:
				best_value = v
				best = i
		return _towards_gate(world, best)
	if world.boss.active:
		return world.boss.x
	return Bot.densest_x(world)


func _towards_gate(world: SimWorld, i: int) -> float:
	var x0 := world.gate_x_min[i]
	var x1 := world.gate_x_max[i]
	return Bot.squad_x_for_gate(world, (x0 + x1) * 0.5, x1 - x0)
