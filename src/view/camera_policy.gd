class_name CameraPolicy
extends RefCounted
## Which framing a screen gets (P4-A6.1). The closer C4 camera must not cost the player time to
## react, and on a short screen it would: looking down more steeply, it sees less road below the
## HUD. So the candidates are tried from the closest look to the shipped one, each against the
## same limits for every army size, and the first that keeps them all is taken. The choice belongs
## to the screen, never to the head count: while an army grows the pitch stands still and only the
## distance follows it.

enum Kind { C4, C4_FLAT, PULLED, SHIPPED }
## What a framing can fail at.
enum Limit { NONE, GATE, BOSS, WARNING, SIDES, BOTTOM }

const NAMES: PackedStringArray = ["C4", "C4 flat", "C4 pulled back", "original"]
const STEEP := 38.0
const FLAT := 32.0
## Most seconds of reaction time a gate row may lose against the shipped camera.
const MAX_REACTION_LOSS := 0.3
## Tolerance in metres, or pixels, for limits a framing meets exactly.
const SLACK := 0.001
## How many times further away than the shipped camera a pulled back one is looked for.
const PULL_REACH := 2.0

var kind: Kind = Kind.SHIPPED
var pitch: float = FLAT
## The settled framing of every army size: distance and drop, index n - 1.
var _distance := PackedFloat32Array()
var _drop := PackedFloat32Array()
var _framing: CameraFraming
## Shipped framings of the real army, which the limits compare with.
var _shipped: Array[CameraFraming.Plan] = []


## Chooses for the screen `framing` is set to.
func _init(framing: CameraFraming) -> void:
	_framing = framing
	for n in range(1, ArmyGrid.CAPACITY + 1):
		_shipped.append(framing.shipped(n))
	_decide()


func name() -> String:
	return NAMES[kind]


## The settled framing for an army of n.
func plan(n: int) -> CameraFraming.Plan:
	var i := clampi(n, 1, ArmyGrid.CAPACITY) - 1
	return CameraFraming.Plan.new(deg_to_rad(pitch), _distance[i], _drop[i])


func shipped(n: int) -> CameraFraming.Plan:
	return _shipped[clampi(n, 1, ArmyGrid.CAPACITY) - 1]


## C4 at this pitch for every army size, whatever the limits say.
func plain(degrees: float) -> Array[CameraFraming.Plan]:
	var out: Array[CameraFraming.Plan] = []
	for n in range(1, ArmyGrid.CAPACITY + 1):
		out.append(_framing.c4(n, deg_to_rad(degrees)))
	return out


## Metres from which an army of n must be able to read a gate row: road_ahead and at most
## MAX_REACTION_LOSS less than shipped, but where the shipped camera cannot do road_ahead itself,
## as much as it does.
func required_road(n: int) -> float:
	var usual := _framing.readable_road(shipped(n))
	var ahead := _framing.scene.road_ahead
	if usual <= ahead:
		return usual
	return maxf(ahead, usual - MAX_REACTION_LOSS * _framing.scene.scroll_speed)


func keeps_limits(plans: Array[CameraFraming.Plan]) -> bool:
	for n in range(1, plans.size() + 1):
		if broken(plans[n - 1], n) != Limit.NONE:
			return false
	return true


## The first limit this framing of n soldiers breaks. The boss's head is also judged with the
## camera jolted down as far as a shake goes; a gate row is read over seconds, a shake is over in a
## quarter of one, so the road is judged at rest. BattleCamera holds back the jolts that would push
## the army or the lane out at the sides and at the bottom.
func broken(at: CameraFraming.Plan, n: int) -> Limit:
	if _framing.readable_road(at) < required_road(n) - SLACK:
		return Limit.GATE
	for jolt: float in [0.0, -BattleCamera.SHAKE_METRES]:
		# Whole below the HUD, or showing as much as it does with the shipped camera.
		var usual := _framing.boss_clearance(shipped(n), jolt)
		if _framing.boss_clearance(at, jolt) < minf(usual, 0.0) - SLACK:
			return Limit.BOSS
	if not _framing.shows_warnings(at):
		return Limit.WARNING
	if at.distance < _framing.nearest_distance(n, at.angle) - SLACK:
		return Limit.SIDES
	if not _framing.shows_ground(at, _framing.grid.depth(n) + CameraFraming.BODY_BEHIND):
		return Limit.BOTTOM
	return Limit.NONE


func _decide() -> void:
	for degrees: float in [STEEP, FLAT]:
		var plans := plain(degrees)
		if keeps_limits(plans):
			_take(Kind.C4 if degrees == STEEP else Kind.C4_FLAT, degrees, plans)
			return
	_take(Kind.SHIPPED, CameraFraming.SHIPPED_PITCH, _shipped)
	# The flat pitch needs less, so it goes first and the search at the steep one can stop early.
	var least := INF
	for degrees: float in [FLAT, STEEP]:
		var near := plain(degrees)
		var plans := _pulled(near, least)
		if not plans.is_empty() and _closer_than_shipped(plans):
			least = _longest_pull(near, plans)
			_take(Kind.PULLED, degrees, plans)


## Each plan moved away until it keeps the limits, no further; empty if one cannot, or needs
## `most` metres or more. The army stays as low on the screen as it may stand, so the move is a
## little shorter than straight along the view axis.
func _pulled(near: Array[CameraFraming.Plan], most: float) -> Array[CameraFraming.Plan]:
	var out: Array[CameraFraming.Plan] = []
	for n in range(1, near.size() + 1):
		var to := _pulled_one(near[n - 1], n)
		if to == null or to.distance - near[n - 1].distance >= most:
			return []
		out.append(to)
	return out


func _pulled_one(near: CameraFraming.Plan, n: int) -> CameraFraming.Plan:
	if broken(near, n) == Limit.NONE:
		return near
	var low := near.distance
	var high := maxf(low, shipped(n).distance) * PULL_REACH
	if broken(_framing.low_plan(n, high, near.angle), n) != Limit.NONE:
		return null
	for k in CameraFraming.SEARCH_STEPS:
		var middle := (low + high) * 0.5
		if broken(_framing.low_plan(n, middle, near.angle), n) == Limit.NONE:
			high = middle
		else:
			low = middle
	return _framing.low_plan(n, high, near.angle)


static func _longest_pull(
	near: Array[CameraFraming.Plan], plans: Array[CameraFraming.Plan]
) -> float:
	var out := 0.0
	for i in plans.size():
		out = maxf(out, plans[i].distance - near[i].distance)
	return out


## Pulled back so far that soldiers come out smaller than shipped, there is nothing left to gain.
## Judged over all army sizes: one that is a pixel shorter must not cost the others the closer look.
func _closer_than_shipped(plans: Array[CameraFraming.Plan]) -> bool:
	var gained := 0.0
	for n in range(1, plans.size() + 1):
		var usual := _framing.soldier_pixels(shipped(n), n)
		gained += _framing.soldier_pixels(plans[n - 1], n) / usual - 1.0
	return gained > 0.0


func _take(p_kind: Kind, degrees: float, plans: Array[CameraFraming.Plan]) -> void:
	kind = p_kind
	pitch = degrees
	_distance.clear()
	_drop.clear()
	for at in plans:
		_distance.append(at.distance)
		_drop.append(at.drop)
