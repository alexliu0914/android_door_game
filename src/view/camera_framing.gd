class_name CameraFraming
extends RefCounted
## Camera geometry for one screen (P4-A6.1): where the camera stands for an army of n, and what
## can be read on the road from there. Pure numbers, no node; CameraPolicy picks between the
## framings made here and BattleCamera eases towards the pick.
##
## Two framings. "Shipped" (P3-12) looks down 32 degrees and eases back along its axis for a big
## army. "C4" (P4-A6.0) comes closer: a soldier is C4_FACTOR times as tall as in the approved C2
## pictures of the same army, as far as the lane's width allows, with the army as low on the
## screen as it may stand, which leaves the most road ahead.
##
## A camera is described from the army's front line on the ground: `distance` along the view axis
## and `drop` below it, both in metres. Lengths on screen are tangents of the view angle until the
## last step, so one framing holds for any resolution.

## Field of view across the screen (scenes/battle.tscn, KEEP_WIDTH).
const FOV := 52.0
## The shipped framing. Share of the screen height the front row sits at with a small army, half
## the metres the screen spans there, and how low and how wide a big army may reach.
const SHIPPED_PITCH := 32.0
const SHIPPED_FRONT_Y := 0.81
const SHIPPED_HALF_WIDTH := 5.8
const SHIPPED_BOTTOM := 0.93
const SHIPPED_SIDE := 0.92
const SHIPPED_BODY_PAD := 0.4
const C4_FACTOR := 1.20
## How much further apart than the real ones a small squad stood in the C2 pictures.
const C2_SPREAD := 1.30
## C4: lowest place for the front row, and for the heels of the rearmost, as shares of the height.
const LOWEST_FRONT := 0.84
const LOWEST_REAR := 0.95
## Behind a soldier's middle, cape and pack included.
const BODY_BEHIND := 0.3
## Room on the ground beside a soldier's middle, and the share of the half width it may use. The
## widest the model gets is 0.28 m, but its head and shoulders stand nearer to the camera than its
## feet and reach further out on screen.
const BODY_SIDE := 0.39
const EDGE_LIMIT := 0.99
## A soldier's outline from above and behind, for its height on screen: a ball this high above the
## ground and this far ahead of its middle, down to a heel this far behind. Fitted to outlines
## measured from 32 to 40 degrees, within 2.3 pixels.
const BALL_HEIGHT := 0.30
const BALL_AHEAD := 0.05
const BALL_RADIUS := 0.42
const HEEL_BEHIND := 0.14
## Halvings of a distance search; the last step is under a millimetre.
const SEARCH_STEPS := 16


## What the camera needs to know about the game, all of it from data/*.json and the drawn sizes.
class Scene:
	extends RefCounted
	var lane_width: float
	var spacing: float
	var squeeze_ratio: float
	var soldier_radius: float
	var spawn_z: float
	var scroll_speed: float
	## Metres of road a gate row must be readable over: it is seen before the last one's place in
	## the schedule is over and stays in sight while it is shot at.
	var road_ahead: float
	## Middle of the boss where it enters and where it stands closest to the army.
	var boss_home_z: float
	var boss_near_z: float
	var boss_depth: float
	var boss_half_width: float
	## How far behind the front line a warned circle reaches (a jump's landing).
	var warned_rear: float
	## Where the last enemy of a wave appears, and how fast enemies come closer while the squad runs.
	var enemy_spawn_z: float
	var enemy_speed: float
	var enemy_height: float = BattleView.ENEMY_HEIGHT
	var boss_height: float = BossView.HEIGHT * (1.0 + BossView.HEAD_SIZE.y)
	var gate_height: float = GateSlot.HEIGHT

	static func from_registry(registry: DataRegistry) -> Scene:
		var out := Scene.new()
		var battle := registry.battle
		var unit := registry.units[battle.squad_unit]
		out.lane_width = battle.lane_width
		out.spacing = battle.formation_spacing
		out.squeeze_ratio = battle.squeeze_ratio
		out.soldier_radius = unit.radius
		out.spawn_z = battle.spawn_z
		out.scroll_speed = battle.scroll_speed
		var gap := 0.0
		for level in registry.levels:
			gap = maxf(gap, level.encounters.gap_max)
			var enemy := registry.enemies[level.wave_enemy]
			out.enemy_speed = maxf(out.enemy_speed, enemy.speed + battle.scroll_speed)
		out.enemy_spawn_z = battle.spawn_z - battle.spawn_depth
		out.road_ahead = unit.attack_range + gap * battle.scroll_speed
		out.boss_near_z = -INF
		for boss in registry.bosses:
			var near := -boss.near_gap - boss.depth * 0.5 if boss.has_motion else boss.home_z
			out.boss_home_z = minf(out.boss_home_z, boss.home_z)
			out.boss_near_z = maxf(out.boss_near_z, near)
			for radius in boss.jump_radius:
				out.warned_rear = maxf(out.warned_rear, boss.jump_reach + radius)
			out.boss_depth = maxf(out.boss_depth, boss.depth)
			out.boss_half_width = maxf(out.boss_half_width, boss.width * 0.5 * BossView.DRAW_WIDEN)
		return out


class Plan:
	extends RefCounted
	## Downward tilt in radians.
	var angle: float
	var distance: float
	var drop: float

	func _init(p_angle: float, p_distance: float, p_drop: float) -> void:
		angle = p_angle
		distance = p_distance
		drop = p_drop

	func transform() -> Transform3D:
		var basis := Basis(Vector3.RIGHT, -angle)
		return Transform3D(basis, basis.z * distance + basis.y * drop)


var scene: Scene
var grid: ArmyGrid
## The screen in layout pixels, what the camera hole and the gesture bar take of it, and the HUD
## below the camera hole.
var screen := Vector2(1080.0, 1920.0)
var safe_top: float = 0.0
var safe_bottom: float = 0.0
var hud_height: float = 0.0
## Closest distance per head count for each pitch; the screen's height has no part in it.
var _nearest := {}


func _init(p_scene: Scene) -> void:
	scene = p_scene
	grid = ArmyGrid.new(scene.spacing)


func set_screen(size: Vector2, top: float, bottom: float, hud: float) -> void:
	screen = size
	safe_top = top
	safe_bottom = bottom
	hud_height = hud


## Tangents of half the field of view across (x) and up (y).
func tangents() -> Vector2:
	var across := tan(deg_to_rad(FOV * 0.5))
	return Vector2(across, across * screen.y / screen.x)


## The shipped framing for an army reaching `extent` (x to the side, y to the rear).
static func shipped_for(tans: Vector2, extent: Vector2) -> Plan:
	var angle := deg_to_rad(SHIPPED_PITCH)
	var rest := SHIPPED_HALF_WIDTH / tans.x
	var drop := rest * (SHIPPED_FRONT_Y * 2.0 - 1.0) * tans.y
	var rear := extent.y + SHIPPED_BODY_PAD
	var lowest := (SHIPPED_BOTTOM * 2.0 - 1.0) * tans.y
	var for_rear := (drop + rear * sin(angle)) / lowest + rear * cos(angle)
	var for_sides := (extent.x + SHIPPED_BODY_PAD) / (SHIPPED_SIDE * tans.x)
	return Plan.new(angle, maxf(rest, maxf(for_rear, for_sides)), drop)


## The shipped framing for the real formation of n against a wall, `spread` times as far apart.
func shipped(n: int, spread: float = 1.0) -> Plan:
	var deep := (grid.rear_z(n) - grid.front_z(n)) * scene.spacing * spread
	return shipped_for(tangents(), Vector2(wall_x(), deep))


func c4(n: int, angle: float) -> Plan:
	var near := nearest_distance(n, angle)
	var wish := C4_FACTOR * _height_in_c2(n)
	if _height_at(n, near, angle) <= wish:
		return low_plan(n, near, angle)
	var far := near * 4.0
	for k in SEARCH_STEPS:
		var middle := (near + far) * 0.5
		if _height_at(n, middle, angle) > wish:
			near = middle
		else:
			far = middle
	return low_plan(n, near, angle)


## The framing at this distance with the army as low on the screen as it may stand: heels above
## the bottom edge or the gesture bar, a warned circle whole in the picture, and the front row not
## lower than LOWEST_FRONT.
func low_plan(n: int, distance: float, angle: float) -> Plan:
	var up := tangents().y
	var lowest := (LOWEST_FRONT * 2.0 - 1.0) * up * distance
	var rear := _drop_for(grid.depth(n) + BODY_BEHIND, lowest_rear(), distance, angle)
	var warned := _drop_for(scene.warned_rear, bottom_edge(), distance, angle)
	return Plan.new(angle, distance, minf(lowest, minf(rear, warned)))


## The closest camera that still shows every figure whole with the army pressed against either
## wall, and the lane's edges beside the army's middle, where it is widest.
func nearest_distance(n: int, angle: float) -> float:
	if not _nearest.has(angle):
		_nearest[angle] = _nearest_table(angle)
	return (_nearest[angle] as PackedFloat32Array)[clampi(n, 1, ArmyGrid.CAPACITY) - 1]


## The furthest a soldier's middle gets from the lane's.
func wall_x() -> float:
	return scene.lane_width * 0.5 - scene.soldier_radius


## Metres ahead, at most `furthest`, from which something `tall` stands in full below the HUD;
## unless told otherwise a gate row, seen at most from where rows appear. `jolt` moves the camera up
## by so many metres (a shake).
func readable_road(
	plan: Plan, jolt: float = 0.0, tall: float = scene.gate_height, furthest: float = -scene.spawn_z
) -> float:
	var top := top_edge()
	var gained := sin(plan.angle) - top * cos(plan.angle)
	# The horizon itself lies below the HUD: everything that far is in sight.
	if gained <= 0.0:
		return furthest
	var spare := top * (plan.distance - tall * sin(plan.angle)) - tall * cos(plan.angle)
	return clampf((spare + plan.drop + jolt) / gained, 0.0, furthest)


## Pixels between the HUD and the top of the boss's head, standing anywhere from home to its
## closest; negative while the HUD covers some of it.
func boss_clearance(plan: Plan, jolt: float = 0.0) -> float:
	var top := -INF
	var half := scene.boss_depth * BossView.HEAD_SIZE.z * 0.5
	# Along the way the place on screen only ever moves one way, so the ends are enough.
	for z: float in [scene.boss_home_z - half, scene.boss_near_z + half]:
		top = maxf(top, _up(plan, Vector3(0.0, scene.boss_height, z), jolt))
	return (top_edge() - top) / tangents().y * 0.5 * screen.y


## The same at the top of a jump from home onto the front line.
func jump_clearance(plan: Plan) -> float:
	var head := scene.boss_height * (1.0 + BossPose.JUMP_STRETCH) + BossPose.JUMP_HEIGHT
	return project(plan, Vector3(0.0, head, scene.boss_home_z * 0.5)).y - safe_top - hud_height


## Pixels a soldier in the middle of the drawn army is tall.
func soldier_pixels(plan: Plan, n: int) -> float:
	return _height(plan, grid.depth(n) * 0.5) / tangents().y * 0.5 * screen.y


## Where a point of the lane appears, in pixels from the top left.
func project(plan: Plan, point: Vector3, jolt := Vector2.ZERO) -> Vector2:
	var side := (point.x - jolt.x) / (_depth(plan, point) * tangents().x)
	var up := _up(plan, point, jolt.y) / tangents().y
	return Vector2(1.0 + side, 1.0 - up) * 0.5 * screen


## The HUD's lower edge, as a tangent up from the axis.
func top_edge() -> float:
	return (1.0 - 2.0 * (safe_top + hud_height) / screen.y) * tangents().y


## The bottom of the picture or the top of the gesture bar, as a tangent down from the axis.
func bottom_edge() -> float:
	return (1.0 - 2.0 * safe_bottom / screen.y) * tangents().y


## Where the heels of the rearmost may stand, measured the same way.
func lowest_rear() -> float:
	return minf((LOWEST_REAR * 2.0 - 1.0) * tangents().y, bottom_edge())


## Whether the ground a boss warns, from its front at home to the army, shows from one side of the
## lane to the other below the HUD, and the rear of a warned circle above the bottom edge.
func shows_warnings(plan: Plan) -> bool:
	var half := scene.lane_width * 0.5
	var front := Vector3(half, 0.0, scene.boss_home_z + scene.boss_depth * 0.5)
	var below := _up(plan, front, 0.0) <= top_edge() and shows_ground(plan, scene.warned_rear)
	return below and half <= plan.distance * tangents().x


## Whether the ground `z` behind the front line is above the bottom edge and the gesture bar.
func shows_ground(plan: Plan, z: float) -> bool:
	return -_up(plan, Vector3(0.0, 0.0, z), 0.0) <= bottom_edge()


## Metres the camera may move sideways (x) and up (y) before an army reaching `extent`, or the
## lane's edge at the front line, leaves the picture.
func room(plan: Plan, n: int, extent: Vector2) -> Vector2:
	var across := tangents().x
	var army := (plan.distance - nearest_distance(n, plan.angle)) * across
	var lane := plan.distance * across - scene.lane_width * 0.5
	var side := minf(army + wall_x() - extent.x, lane)
	var lowest := _drop_for(extent.y + BODY_BEHIND, bottom_edge(), plan.distance, plan.angle)
	return Vector2(maxf(side, 0.0), maxf(lowest - plan.drop, 0.0))


## `plan` pulled back along its axis as far as an army of n that reaches `extent` right now needs:
## walking in or closing up, it may stand further out than the settled formation.
func widened(plan: Plan, n: int, extent: Vector2) -> Plan:
	var heels := extent.y + BODY_BEHIND
	var low := (plan.drop + heels * sin(plan.angle)) / lowest_rear() + heels * cos(plan.angle)
	var behind := maxf(extent.y - grid.depth(n), 0.0)
	var beside := maxf(extent.x - wall_x(), 0.0) / (EDGE_LIMIT * tangents().x)
	var side := nearest_distance(n, plan.angle) + behind * cos(plan.angle) + beside
	return Plan.new(plan.angle, maxf(plan.distance, maxf(low, side)), plan.drop)


## The drop that puts the ground `z` behind the front line on the line `edge`.
func _drop_for(z: float, edge: float, distance: float, angle: float) -> float:
	return edge * (distance - z * cos(angle)) - z * sin(angle)


func _depth(plan: Plan, point: Vector3) -> float:
	return plan.distance - point.y * sin(plan.angle) - point.z * cos(plan.angle)


func _up(plan: Plan, point: Vector3, jolt: float) -> float:
	var above := point.y * cos(plan.angle) - point.z * sin(plan.angle) - plan.drop - jolt
	return above / _depth(plan, point)


func _nearest_table(angle: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	# Widest slot of every row so far: a bigger army only adds slots.
	var widest := PackedFloat32Array()
	widest.resize(ArmyGrid.WIDTH)
	widest.fill(-1.0)
	var filled := 0
	var half_lane := scene.lane_width * 0.5
	var across := EDGE_LIMIT * tan(deg_to_rad(FOV * 0.5))
	for n in range(1, ArmyGrid.CAPACITY + 1):
		while filled < ArmyGrid.drawn_count(n):
			var at := grid.points[filled]
			var row := roundi(at.y / ArmyGrid.ROW) + ArmyGrid.REACH
			widest[row] = maxf(widest[row], absf(at.x))
			filled += 1
		# SquadSim.lane_limit: so far the squad's middle goes.
		var extent := grid.half_width(n) * scene.spacing + scene.soldier_radius
		var limit := maxf(half_lane - extent * (1.0 - scene.squeeze_ratio), 0.0)
		var gap := grid.gap(n)
		var shift := grid.shift(n)
		var need := half_lane / across + grid.depth(n) * 0.5 * cos(angle)
		for row in ArmyGrid.WIDTH:
			if widest[row] >= 0.0:
				var x := minf(limit + widest[row] * gap, wall_x()) + BODY_SIDE
				var z := shift + (row - ArmyGrid.REACH) * ArmyGrid.ROW * gap
				need = maxf(need, x / across + z * cos(angle))
		out.append(need)
	return out


## Height on screen, as a tangent, of a soldier at z behind the front line.
func _height(plan: Plan, z: float) -> float:
	var feet := -_up(plan, Vector3(0.0, 0.0, z + HEEL_BEHIND), 0.0)
	var ball := Vector3(0.0, BALL_HEIGHT, z - BALL_AHEAD)
	var depth := _depth(plan, ball)
	var up := _up(plan, ball, 0.0) * depth
	var square := BALL_RADIUS * BALL_RADIUS
	var edge := up * depth + BALL_RADIUS * sqrt(up * up + depth * depth - square)
	return edge / (depth * depth - square) + feet


func _height_at(n: int, distance: float, angle: float) -> float:
	return _height(low_plan(n, distance, angle), grid.depth(n) * 0.5)


## The same in the C2 pictures, standing still in the middle.
func _height_in_c2(n: int) -> float:
	var small := (
		1.0 + (C2_SPREAD - 1.0) * (ArmyGrid.spread(n) - 1.0) / (ArmyGrid.SMALL_SPREAD - 1.0)
	)
	return _height(shipped(n, small), grid.depth(n) * 0.5 * small / ArmyGrid.spread(n))
