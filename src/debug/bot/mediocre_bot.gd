class_name MediocreBot
extends Bot
## TEST_PLAN.md section 4 "mediocre", the casual player: picks a random gate of each row and only
## looks again every REACT_SECONDS, so it reacts late to warned charges and shifting enemies.

const REACT_SECONDS := 0.5

var _rng := RandomNumberGenerator.new()
var _timer: float = 0.0
var _target_x: float = 0.0
var _row: int = -1
var _gate_centre: float = 0.0
var _gate_width: float = 0.0


func _init(p_registry: DataRegistry, p_seed: int) -> void:
	super(p_registry)
	_rng.seed = p_seed


func choose_x(world: SimWorld) -> float:
	_timer -= SimWorld.DT
	if _timer <= 0.0:
		_timer += REACT_SECONDS
		_target_x = _look(world)
	return _target_x


func _look(world: SimWorld) -> float:
	var dodge := Bot.dodge_x(world)
	if not is_nan(dodge):
		return dodge
	var row := Bot.next_row(world)
	if not row.is_empty():
		if world.gate_row[row[0]] != _row:
			_row = world.gate_row[row[0]]
			var pick := row[_rng.randi_range(0, row.size() - 1)]
			_gate_centre = (world.gate_x_min[pick] + world.gate_x_max[pick]) * 0.5
			_gate_width = world.gate_x_max[pick] - world.gate_x_min[pick]
		return Bot.squad_x_for_gate(world, _gate_centre, _gate_width)
	if world.boss.active:
		return world.boss.x
	return Bot.densest_x(world)
