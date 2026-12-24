extends SceneTree
## Prints, as a Markdown table, which camera framing CameraPolicy picks for a range of screens and
## what it costs and gains against the shipped camera (P4-A6.1). Every distance, time and
## clearance is the worst over armies of 1 to 300; "a / b" is shipped / chosen. A second table does
## the same for ordinary enemies: from how far one is seen in full, how long until it reaches the
## front row, and how tall it is on screen.
##
## Usage: godot --headless --path . --script res://src/debug/camera_report_cli.gd [-- --hud=290]

const HEIGHTS: PackedInt32Array = [2400, 2316, 1920, 1620, 1440]
const WIDTH := 1080
## Pixels at the top and bottom of the screen.
const SAFE_AREAS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(80.0, 0.0), Vector2(90.0, 48.0), Vector2(120.0, 60.0)
]
const SIZES: PackedInt32Array = [1, 10, 30, 100, 300]
const COLUMNS: PackedStringArray = [
	"viewport",
	"safe top/bottom",
	"framing",
	"pitch",
	"readable m: original / plain C4 / chosen",
	"reaction time vs original, s",
	"pulled back m",
	"boss head below HUD, px",
	"same at a jump's top, px",
	"soldier px at 1/10/30/100/300, original",
	"chosen",
]
const ENEMY_COLUMNS: PackedStringArray = [
	"viewport",
	"safe top/bottom",
	"framing",
	"enemy seen from m, 1 to 300 soldiers",
	"seconds until contact",
	"seconds until in rifle range",
	"worst change, s (soldiers)",
	"enemy px at 18 m",
	"enemy px at 30 m",
]


func _initialize() -> void:
	var hud := 290.0
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--hud=") or not arg.trim_prefix("--hud=").is_valid_float():
			printerr("usage: camera_report_cli.gd [-- --hud=PIXELS]")
			quit(2)
			return
		hud = float(arg.trim_prefix("--hud="))
	var registry := DataRegistry.load_dir()
	if not registry.is_valid():
		for error in registry.errors:
			printerr(error)
		quit(1)
		return
	var framing := CameraFraming.new(CameraFraming.Scene.from_registry(registry))
	print("| " + " | ".join(COLUMNS) + " |")
	print("|" + "---|".repeat(COLUMNS.size()))
	var enemies: PackedStringArray = []
	var rifle := registry.units[registry.battle.squad_unit].attack_range
	for height in HEIGHTS:
		for safe in SAFE_AREAS:
			framing.set_screen(Vector2(WIDTH, height), safe.x, safe.y, hud)
			print("| " + " | ".join(_row(framing)) + " |")
			enemies.append("| " + " | ".join(_enemy_row(framing, rifle)) + " |")
	print("\n| " + " | ".join(ENEMY_COLUMNS) + " |")
	print("|" + "---|".repeat(ENEMY_COLUMNS.size()))
	print("\n".join(enemies))
	quit(0)


func _row(framing: CameraFraming) -> PackedStringArray:
	var policy := CameraPolicy.new(framing)
	var plain := policy.plain(CameraPolicy.STEEP)
	var road := Vector3.INF
	var lost := INF
	var pulled := 0.0
	var boss := Vector2.INF
	var jump := Vector2.INF
	for n in range(1, ArmyGrid.CAPACITY + 1):
		var usual := policy.shipped(n)
		var plan := policy.plan(n)
		var now := framing.readable_road(plan)
		var was := framing.readable_road(usual)
		road = road.min(Vector3(was, framing.readable_road(plain[n - 1]), now))
		lost = minf(lost, (now - was) / framing.scene.scroll_speed)
		if policy.kind == CameraPolicy.Kind.PULLED:
			var close := framing.c4(n, plan.angle)
			pulled = maxf(pulled, plan.distance - close.distance)
		boss = boss.min(Vector2(framing.boss_clearance(usual), framing.boss_clearance(plan)))
		jump = jump.min(Vector2(framing.jump_clearance(usual), framing.jump_clearance(plan)))
	return [
		"%dx%d" % [WIDTH, roundi(framing.screen.y)],
		"%d/%d" % [roundi(framing.safe_top), roundi(framing.safe_bottom)],
		policy.name(),
		"%.0f" % policy.pitch,
		"%.2f / %.2f / %.2f" % [road.x, road.y, road.z],
		"%.2f" % lost,
		"%.2f" % pulled,
		"%.0f / %.0f" % [boss.x, boss.y],
		"%.0f / %.0f" % [jump.x, jump.y],
		_heights(framing, policy.shipped),
		_heights(framing, policy.plan),
	]


func _enemy_row(framing: CameraFraming, rifle: float) -> PackedStringArray:
	var policy := CameraPolicy.new(framing)
	var speed := framing.scene.enemy_speed
	var seen := Vector2.INF
	var change := INF
	var changed_at := 0
	var tall := {18.0: Vector2.INF, 30.0: Vector2.INF}
	for n in range(1, ArmyGrid.CAPACITY + 1):
		var usual := policy.shipped(n)
		var plan := policy.plan(n)
		var road := Vector2(_enemy_road(framing, usual), _enemy_road(framing, plan))
		seen = seen.min(road)
		if (road.y - road.x) / speed < change:
			change = (road.y - road.x) / speed
			changed_at = n
		for z: float in tall:
			var pixels := Vector2(_enemy_pixels(framing, usual, z), _enemy_pixels(framing, plan, z))
			tall[z] = (tall[z] as Vector2).min(pixels)
	var in_range := (seen - Vector2(rifle, rifle)) / speed
	return [
		"%dx%d" % [WIDTH, roundi(framing.screen.y)],
		"%d/%d" % [roundi(framing.safe_top), roundi(framing.safe_bottom)],
		policy.name(),
		"%.2f / %.2f" % [seen.x, seen.y],
		"%.2f / %.2f" % [seen.x / speed, seen.y / speed],
		"%.2f / %.2f" % [in_range.x, in_range.y],
		"%.2f (%d)" % [change, changed_at],
		"%.0f / %.0f" % [tall[18.0].x, tall[18.0].y],
		"%.0f / %.0f" % [tall[30.0].x, tall[30.0].y],
	]


## Metres ahead from which an enemy stands in full below the HUD, at most where the last appear.
func _enemy_road(framing: CameraFraming, plan: CameraFraming.Plan) -> float:
	var scene := framing.scene
	return framing.readable_road(plan, 0.0, scene.enemy_height, -scene.enemy_spawn_z)


func _enemy_pixels(framing: CameraFraming, plan: CameraFraming.Plan, z: float) -> float:
	var top := framing.project(plan, Vector3(0.0, framing.scene.enemy_height, -z))
	return framing.project(plan, Vector3(0.0, 0.0, -z)).y - top.y


func _heights(framing: CameraFraming, plan_of: Callable) -> String:
	var parts: PackedStringArray = []
	for n in SIZES:
		parts.append("%.0f" % framing.soldier_pixels(plan_of.call(n), n))
	return "/".join(parts)
