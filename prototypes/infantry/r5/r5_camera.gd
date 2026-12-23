extends RefCounted
## The camera of each display mode, as numbers: no node, the preview copies transform() onto its
## Camera3D. BASELINE and C2 are the game's camera (BattleCamera: 32 degrees, front row 19 % above
## the bottom, easing back along its axis for a big army), C2 framing the spread-out small squad.
## C4 looks down more steeply and comes closer: a soldier is `factor` times as tall as in C2 at the
## same army size, as far as the limits allow.
##
## A camera is described from the army's front line on the ground: `distance` along the view axis
## and `drop` below it, both in metres.

const Rules := preload("res://prototypes/infantry/r5/r5_rules.gd")

## Field of view across the screen (scenes/battle.tscn, KEEP_WIDTH).
const FOV := 52.0
## A soldier's outline as seen from above and behind, for its height on screen: a ball this high
## above the ground and this far ahead of its middle, down to a heel this far behind. Fitted to
## the outlines measured for R5-2 (army_scan.py: 32 and 40 degrees, 10 to 300 soldiers), within
## 2.3 pixels of a 1080 wide screen, where a soldier is 48 to 81 pixels tall.
const BALL_HEIGHT := 0.30
const BALL_AHEAD := 0.05
const BALL_RADIUS := 0.42
const HEEL_BEHIND := 0.14
const C4_PITCHES: Array[float] = [32.0, 36.0, 38.0, 40.0]
const C4_FACTORS: Array[float] = [1.00, 1.15, 1.20, 1.25, 1.30]
## The game's HUD below the safe area, in pixels of a 1080 wide screen: margin, level bar, head
## count, power and bonus line (BattleHud). Gates and the boss must be readable below it.
const HUD_HEIGHT := 290.0
const HUD_SCREEN_WIDTH := 1080.0
## C4: lowest place for the front row, and for the heels of the rearmost, as shares of the height.
const LOWEST_FRONT := 0.84
const LOWEST_REAR := 0.95
## Half a soldier across, cape and pack included, and behind its middle.
const BODY_HALF := 0.3
const EDGE_LIMIT := 0.99


## One framing: where the camera stands and what became of the wish.
class Plan:
	extends RefCounted
	var origin := Vector3.ZERO
	var pitch: float = BattleCamera.PITCH_DEGREES
	var distance: float = 1.0
	var drop: float = 0.0
	## Height of a soldier compared with C2: asked for, given, and the most the limits allow.
	var requested: float = 1.0
	var applied: float = 1.0
	var reachable: float = 1.0


var mode: Rules.Mode = Rules.Mode.C2
var pitch: float = 38.0
var factor: float = 1.20
var spread_at_30: float = Rules.C4_SPREAD
var screen := Vector2(1080.0, 1920.0)
## Pixels at the top (camera hole) and bottom (gesture bar) that must stay free.
var safe_top: float = 0.0
var safe_bottom: float = 0.0
var plan := Plan.new()

var _battle: BattleDef
var _level: LevelDef
var _boss: BossDef
var _range: float
var _radius: float
var _spacing: float
var _origin := Vector3.ZERO
var _pitch: float = BattleCamera.PITCH_DEGREES
var _eased: bool = false
## What the current C4 plan was made for; empty in the other modes.
var _wish := []


func _init() -> void:
	var registry := DataRegistry.load_dir()
	_battle = registry.battle
	_level = registry.levels[0]
	_boss = registry.bosses[_level.boss]
	_range = registry.units[_battle.squad_unit].attack_range
	_radius = registry.units[_battle.squad_unit].radius
	_spacing = _battle.formation_spacing


## Eases towards the framing of an army of n: `extent` is Army.extent(), `spread` Army.spread().
func follow(n: int, extent: Vector2, spread: float, delta: float) -> void:
	if mode == Rules.Mode.C4:
		# Worked out from the settled formation, so it only changes with one of these.
		var wish := [n, pitch, factor, spread_at_30, screen, safe_top, safe_bottom]
		if wish != _wish:
			_wish = wish
			plan = plan_c4(n)
	else:
		_wish = []
		plan = plan_game(extent, spread)
	if not _eased:
		_origin = plan.origin
		_pitch = plan.pitch
		_eased = true
	var share := 1.0 - exp(-BattleCamera.EASE_RATE * delta)
	_origin = _origin.lerp(plan.origin, share)
	_pitch = lerpf(_pitch, plan.pitch, share)


## The next follow() starts on its framing instead of easing there (a new run, another screen).
func reset() -> void:
	_eased = false


func transform() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(_pitch)), _origin)


## The game's own framing for real soldiers reaching `extent` (x to the side, y to the rear),
## drawn `spread` times as far apart.
func plan_game(extent: Vector2, spread: float) -> Plan:
	var out := Plan.new()
	# Spread out it is wider too, but no wider than the lane.
	var half := maxf(extent.x, minf(extent.x * spread, _battle.lane_width * 0.5 - _radius))
	var tans := _tangents()
	var depth := BattleCamera.REST_HALF_WIDTH / tans.x
	var drop := depth * (BattleCamera.SQUAD_SCREEN_Y * 2.0 - 1.0) * tans.y
	var angle := deg_to_rad(out.pitch)
	var rear := extent.y * spread + BattleCamera.BODY_PAD
	var lowest := (BattleCamera.BOTTOM_LIMIT * 2.0 - 1.0) * tans.y
	var for_rear := (drop + rear * sin(angle)) / lowest + rear * cos(angle) - depth
	var sides := BattleCamera.SIDE_LIMIT * tans.x
	var for_sides := (half + BattleCamera.BODY_PAD) / sides - depth
	var pull := maxf(maxf(for_rear, for_sides), 0.0)
	_place(out, depth + pull, drop)
	return out


## C4 for n soldiers: the army as low as it may stand, which leaves the most road ahead, and the
## camera as near as the wish asks for and the lane's width allows. (Tried: letting the army climb
## up the screen as well gains nothing; more of the back shows, but less of the depth.)
func plan_c4(n: int) -> Plan:
	var out := Plan.new()
	out.pitch = pitch
	out.requested = factor
	var rear := _depth_of_army(n, spread_at_30)
	var angle := deg_to_rad(pitch)
	var usual := _height_in_c2(n)
	var distance := _nearest_distance(n, angle)
	out.reachable = _height_when_low(distance, rear, angle) / usual
	out.applied = minf(factor, out.reachable)
	if factor < out.reachable:
		distance = _distance_for(factor * usual, distance, rear, angle)
	_place(out, distance, _lowest_drop(distance, rear, angle))
	return out


## Pixels a soldier in the middle of the drawn army is tall, for a framing of n soldiers.
func soldier_pixels(from: Plan, n: int) -> float:
	var small := Rules.C2_SPREAD
	if mode == Rules.Mode.BASELINE:
		small = 1.0
	elif mode == Rules.Mode.C4:
		small = spread_at_30
	var middle := _depth_of_army(n, small) * 0.5
	var tall := _height(from.distance, from.drop, middle, deg_to_rad(from.pitch))
	return tall / _tangents().y * 0.5 * screen.y


## Where a point of the lane appears, in pixels from the top left.
func project(point: Vector3, from: Plan) -> Vector2:
	var view := Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(from.pitch)), from.origin)
	var local := view.affine_inverse() * point
	var tans := _tangents()
	return Vector2(
		(1.0 + local.x / (-local.z * tans.x)) * 0.5 * screen.x,
		(1.0 - local.y / (-local.z * tans.y)) * 0.5 * screen.y
	)


## Metres of road ahead that must be readable: a gate row is seen before the last one's place in
## the schedule is over (encounters.gap.max) and stays in sight while it is shot at (unit range).
func road_ahead() -> float:
	return _range + _level.encounters.gap_max * _battle.scroll_speed


## Pixels at the top taken by the camera hole and the HUD.
func top_covered() -> float:
	return safe_top + HUD_HEIGHT * screen.x / HUD_SCREEN_WIDTH


## Metres ahead from which a gate row stands in full below the HUD, at most where rows appear.
func readable_road(from: Plan) -> float:
	var angle := deg_to_rad(from.pitch)
	var top := (1.0 - 2.0 * top_covered() / screen.y) * _tangents().y
	var gained := sin(angle) - top * cos(angle)
	var spawn := -_battle.spawn_z
	# The horizon itself lies below the HUD: everything that far is in sight.
	if gained <= 0.0:
		return spawn
	var tall := GateSlot.HEIGHT
	var spare := top * (from.distance - tall * sin(angle)) - tall * cos(angle) + from.drop
	return clampf(spare / gained, 0.0, spawn)


func boss_top() -> Vector3:
	return Vector3(0.0, BossView.HEIGHT * (1.0 + BossView.HEAD_SIZE.y), _boss.home_z)


func gate_top() -> Vector3:
	return Vector3(0.0, GateSlot.HEIGHT, -road_ahead())


func _tangents() -> Vector2:
	var across := tan(deg_to_rad(FOV * 0.5))
	return Vector2(across, across * screen.y / screen.x)


func _place(out: Plan, distance: float, drop: float) -> void:
	var angle := deg_to_rad(out.pitch)
	out.distance = distance
	out.drop = drop
	out.origin = Vector3(
		0.0, sin(angle) * distance + cos(angle) * drop, cos(angle) * distance - sin(angle) * drop
	)


## Metres from the front line to the rearmost figure of n soldiers; C2 and C4 draw as many.
func _depth_of_army(n: int, small: float) -> float:
	var drawn := Rules.drawn_count(n, Rules.Mode.C2)
	var spread := Rules.small_spread(n, small)
	var shift := Rules.figure_shift(n, drawn, spread, _spacing)
	return shift + Rules.rear_z(drawn) * Rules.figure_spacing(n, drawn, spread, _spacing)


## Height on screen, as a tangent, of a soldier at z behind the front line.
func _height(distance: float, drop: float, z: float, angle: float) -> float:
	var heel := z + HEEL_BEHIND
	var feet := (drop + heel * sin(angle)) / (distance - heel * cos(angle))
	var ball := z - BALL_AHEAD
	var up := BALL_HEIGHT * cos(angle) - ball * sin(angle) - drop
	var depth := distance - BALL_HEIGHT * sin(angle) - ball * cos(angle)
	var square := BALL_RADIUS * BALL_RADIUS
	var top := (
		(up * depth + BALL_RADIUS * sqrt(up * up + depth * depth - square))
		/ (depth * depth - square)
	)
	return top + feet


## The same in C2 for the same army, standing still in the middle.
func _height_in_c2(n: int) -> float:
	var extent := Vector2(Rules.half_width(n), Rules.rear_z(n) - Rules.front_z(n)) * _spacing
	var game := plan_game(extent, Rules.small_spread(n, Rules.C2_SPREAD))
	var middle := _depth_of_army(n, Rules.C2_SPREAD) * 0.5
	return _height(game.distance, game.drop, middle, deg_to_rad(game.pitch))


## The closest camera that still shows every figure whole with the army pressed against either
## wall, and the lane's edges beside the army's middle, where it is widest.
func _nearest_distance(n: int, angle: float) -> float:
	var drawn := Rules.drawn_count(n, Rules.Mode.C4)
	var spread := Rules.small_spread(n, spread_at_30)
	var gap := Rules.figure_spacing(n, drawn, spread, _spacing)
	var shift := Rules.figure_shift(n, drawn, spread, _spacing)
	var half_lane := _battle.lane_width * 0.5
	var extent := Rules.half_width(n) * _spacing + _radius
	# SquadSim.lane_limit: so far the squad's middle goes.
	var limit := maxf(half_lane - extent * (1.0 - _battle.squeeze_ratio), 0.0)
	var across := EDGE_LIMIT * _tangents().x
	var out := half_lane / across + _depth_of_army(n, spread_at_30) * 0.5 * cos(angle)
	var points := Rules.points()
	for slot in drawn:
		var x := minf(limit + absf(points[slot].x) * gap, half_lane - _radius) + BODY_HALF
		var z := shift + points[slot].y * gap
		out = maxf(out, x / across + z * cos(angle))
	return out


## The army as low on the screen as it may stand: rear heels above the bottom edge or the gesture
## bar, and the front row not lower than LOWEST_FRONT.
func _lowest_drop(distance: float, rear: float, angle: float) -> float:
	var up := _tangents().y
	var bottom := (minf(LOWEST_REAR, 1.0 - safe_bottom / screen.y) * 2.0 - 1.0) * up
	var heels := rear + BODY_HALF
	var for_rear := bottom * (distance - heels * cos(angle)) - heels * sin(angle)
	return minf((LOWEST_FRONT * 2.0 - 1.0) * up * distance, for_rear)


func _height_when_low(distance: float, rear: float, angle: float) -> float:
	return _height(distance, _lowest_drop(distance, rear, angle), rear * 0.5, angle)


## The distance from which a soldier is `wish` tall, further away than `nearest`.
func _distance_for(wish: float, nearest: float, rear: float, angle: float) -> float:
	var near := nearest
	var far := nearest * 4.0
	for k in 40:
		var middle := (near + far) * 0.5
		if _height_when_low(middle, rear, angle) > wish:
			near = middle
		else:
			far = middle
	return near
