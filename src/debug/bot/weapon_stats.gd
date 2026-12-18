class_name WeaponStats
extends RefCounted
## When a bot's run got its weapon tiers and what became of every weapon barrel (P4-A4.5,
## GAME_BALANCE.md section 18): the tier at fixed times, the first time each tier was reached,
## and per weapon barrel its row, when it appeared, when it reaches the squad and whether it was
## broken. Reads only what a player sees (SimWorld's readouts and events).

const TIMES: PackedInt32Array = [5, 10, 15, 20, 25, 30, 35, 40]
const K := SimEventBuffer.Kind
## A broken barrel is matched to a recorded one no further than this along the lane: x alone
## would match a same-slot barrel of an earlier row that scrolled away unbroken.
const MATCH_DEPTH := 1.5

var _tiers := {}
var _lasting := {}
var _first := {}
## Barrel rows by their scroll-fixed position, in order of appearance: key -> ordinal.
var _rows := {}
var _row_seen := {}
var _barrels := {}
var _prev_tier := 0


func after_step(world: SimWorld, events: SimEventBuffer) -> void:
	var t := world.step_index * SimWorld.DT
	_note_barrels(world, t)
	for e in events.count:
		if events.kind[e] == K.CRATE_BROKEN and events.ival[e] == CrateReward.Kind.WEAPON:
			_note_broken(world, t, events.x[e], events.z[e])
	for tier in range(1, world.weapon_tier + 1):
		if not _first.has(str(tier)):
			_first[str(tier)] = snappedf(t, 0.01)
	for s in TIMES:
		if world.step_index == roundi(s / SimWorld.DT):
			_tiers[str(s)] = world.weapon_tier
			_lasting[str(s)] = [roundi(world.lasting_power), world.soldier_total]
	_prev_tier = world.weapon_tier


func add_to(result: Dictionary) -> void:
	result["w_tier_at"] = _tiers
	result["w_lasting_at"] = _lasting
	result["w_first"] = _first
	result["w_barrels"] = _barrels.values()
	result["w_rows_seen"] = _row_seen.values()


static func _row_key(world: SimWorld, z: float) -> String:
	return "%d" % roundi((z - world.scroll_distance) * 2.0)


func _note_barrels(world: SimWorld, t: float) -> void:
	var c := world.crates
	var xs := c.x
	var zs := c.z
	var hp := c.hp
	var rewards := c.reward
	var half := c.half_width
	for i in c.count:
		var row := _row_key(world, zs[i])
		if not _rows.has(row):
			_rows[row] = _rows.size()
			_row_seen[row] = t
		var key := "%s:%.2f" % [row, xs[i]]
		if rewards[i] != CrateReward.Kind.WEAPON or _barrels.has(key):
			continue
		_barrels[key] = {
			"row": _rows[row],
			"seen": snappedf(t, 0.01),
			"x": xs[i],
			"w": half[i] * 2.0,
			"hp": hp[i],
			"tier_seen": world.weapon_tier,
			"broken": false,
			"zf": zs[i] - world.scroll_distance,
			"arrive": snappedf(t + (-zs[i] / world.scroll_speed), 0.01),
		}


func _note_broken(world: SimWorld, t: float, x: float, z: float) -> void:
	var best := ""
	var nearest := INF
	for key: String in _barrels:
		var b: Dictionary = _barrels[key]
		var depth := absf(b["zf"] - (z - world.scroll_distance))
		var d := absf(b["x"] - x) + depth
		if not b["broken"] and depth < MATCH_DEPTH and d < nearest:
			nearest = d
			best = key
	if best == "":
		return
	_barrels[best]["broken"] = true
	_barrels[best]["broken_at"] = snappedf(t, 0.01)
	_barrels[best]["raised"] = world.weapon_tier > _prev_tier
