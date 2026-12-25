class_name ArmyRules
extends RefCounted
## What the drawn army needs to know of the game's data (P4-A6.1): the formation grid, the lane,
## how fast soldiers walk, and per unit type its radius and its place in the rows. Built once from
## the DataRegistry, so no gameplay number is repeated in view/.

## How much closer to a seat an earlier allocation counts (apportion()): two shares this close are a
## tie, and a tie keeps what is drawn, so a figure does not change its type back and forth.
const TIE := 0.15

var grid: ArmyGrid
var half_lane: float
## Metres per second a soldier walks to its place (battle.json squad.formation_move_speed).
var walk_speed: float
var radius := PackedFloat32Array()
## Where a soldier's middle may go at most, either side of the lane, per unit type.
var edge := PackedFloat32Array()
## Unit types in the order of their rows, front first (Formation sorts by row_priority).
var front_to_rear := PackedInt32Array()


func _init(registry: DataRegistry) -> void:
	var battle := registry.battle
	grid = ArmyGrid.new(battle.formation_spacing)
	half_lane = battle.lane_width * 0.5
	walk_speed = battle.formation_move_speed
	var order := range(registry.units.size())
	order.sort_custom(
		func(a: int, b: int) -> bool:
			return registry.units[a].row_priority < registry.units[b].row_priority
	)
	for type: int in order:
		front_to_rear.append(type)
	for unit in registry.units:
		radius.append(unit.radius)
		edge.append(half_lane - unit.radius)


func types() -> int:
	return radius.size()


## Figures per unit type for `counts` real soldiers: the shares of `due` figures by largest
## remainder. Every type on the field gets at least one, or the player would think it is gone. Of
## two shares within TIE of each other the one that keeps `drawn` (figures per type now) wins.
static func apportion(
	counts: PackedInt32Array, due: int, drawn: PackedInt32Array
) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(counts.size())
	var total := 0
	for n in counts:
		total += n
	if total == 0:
		return out
	var claims := PackedFloat32Array()
	claims.resize(counts.size())
	var left := due
	for type in counts.size():
		var share := float(due) * counts[type] / total
		out[type] = floori(share)
		left -= out[type]
		var kept := type < drawn.size() and drawn[type] > out[type]
		claims[type] = share - out[type] + (TIE if kept else 0.0)
	for seat in left:
		var best := -1
		for type in counts.size():
			if out[type] < counts[type] and (best < 0 or claims[type] > claims[best]):
				best = type
		out[best] += 1
		claims[best] = -1.0
	for type in counts.size():
		if counts[type] > 0 and out[type] == 0:
			out[_largest(out)] -= 1
			out[type] = 1
	return out


## The type of each of the first `due` slots: the grid's rows from the front are handed to the
## types in row order, as the game fills its own rows.
func bands(due: int, shares: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(due)
	var at := 0
	var left := 0
	var type := -1
	for slot in grid.front_order:
		if slot >= due:
			continue
		while left == 0:
			type = front_to_rear[at]
			left = shares[type]
			at += 1
		out[slot] = type
		left -= 1
	return out


static func _largest(values: PackedInt32Array) -> int:
	var best := 0
	for k in range(1, values.size()):
		if values[k] > values[best]:
			best = k
	return best
