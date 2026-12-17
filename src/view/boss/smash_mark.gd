class_name SmashMark
extends Node3D
## The warned rectangle of the boss's ground smash (P4-A2): an orange-red translucent rectangle on
## the ground from the boss's front towards the army, bright edges, and an inner fill that grows
## from the boss's side as the warning runs out. Drawn exactly where the sim's locked rectangle is
## (BossReadout target_x, target_z, smash_width, smash_depth), so the warning and the hit match.
## Like the jump's circle, the edges and a faint tint are drawn again over the soldiers, so a
## large army standing on it never hides it. Shown from the warning until the slam.

const COLOR := Color(1.0, 0.38, 0.08)
const EDGE_COLOR := Color(1.0, 0.55, 0.15, 0.95)
const FILL_COLOR := Color(1.0, 0.3, 0.05)
const ALPHA := Vector2(0.22, 0.5)
const EDGE := 0.12
const OVERLAY_EDGE_ALPHA := Vector2(0.55, 0.95)
const OVERLAY_TINT_ALPHA := 0.22

var area: MeshInstance3D
var fill: MeshInstance3D
var overlay_tint: MeshInstance3D
var edges: Array[MeshInstance3D] = []
var overlay_edges: Array[MeshInstance3D] = []

var _area_material: StandardMaterial3D
var _fill_material: StandardMaterial3D
var _overlay_edge_material: StandardMaterial3D


func _ready() -> void:
	_area_material = BossMarks.flat(COLOR)
	area = _plane(_area_material, 0.035)
	_fill_material = BossMarks.flat(FILL_COLOR)
	fill = _plane(_fill_material, 0.045)
	overlay_tint = _plane(BossMarks.overlay(Color(COLOR, OVERLAY_TINT_ALPHA)), 0.05)
	var edge_material := BossMarks.flat(EDGE_COLOR)
	_overlay_edge_material = BossMarks.overlay(EDGE_COLOR)
	for k in 4:
		edges.append(_box(edge_material))
		overlay_edges.append(_box(_overlay_edge_material))


## Whether the boss is warning a smash right now.
static func shown(boss: BossReadout) -> bool:
	return (
		boss.active
		and boss.attack_kind == BossAttack.Kind.SMASH
		and boss.state == BossSim.State.TELEGRAPH
	)


func render(boss: BossReadout, urgency: float, pulse: float) -> void:
	var on := shown(boss)
	visible = on
	if not on:
		return
	var width := boss.smash_width
	var depth := boss.smash_depth
	var centre := Vector3(boss.target_x, 0.0, boss.target_z + depth * 0.5)
	for m: MeshInstance3D in [area, overlay_tint]:
		m.scale = Vector3(width, 1.0, depth)
		m.position = Vector3(centre.x, m.position.y, centre.z)
	# The fill grows from the boss's side (the near edge) towards the army.
	var filled := depth * clampf(urgency, 0.0, 1.0)
	fill.scale = Vector3(width, 1.0, maxf(filled, 0.01))
	fill.position = Vector3(centre.x, fill.position.y, boss.target_z + filled * 0.5)
	_place_edges(edges, centre, width, depth, 0.06)
	_place_edges(overlay_edges, centre, width, depth, 0.07)
	var glow := lerpf(OVERLAY_EDGE_ALPHA.x, OVERLAY_EDGE_ALPHA.y, maxf(urgency, pulse))
	_overlay_edge_material.albedo_color = Color(EDGE_COLOR, glow)
	_area_material.albedo_color = Color(COLOR, lerpf(ALPHA.x, ALPHA.y, maxf(urgency, pulse * 0.6)))
	_fill_material.albedo_color = Color(FILL_COLOR, lerpf(0.25, 0.55, urgency))


## Left, right, near and far edges of the rectangle.
static func _place_edges(
	boxes: Array[MeshInstance3D], centre: Vector3, width: float, depth: float, y: float
) -> void:
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		boxes[k].scale = Vector3(EDGE, 0.02, depth)
		boxes[k].position = Vector3(centre.x + side * width * 0.5, y, centre.z)
		boxes[k + 2].scale = Vector3(width + EDGE, 0.02, EDGE)
		boxes[k + 2].position = Vector3(centre.x, y, centre.z + side * depth * 0.5)


func _plane(material: StandardMaterial3D, y: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var m := MeshInstance3D.new()
	m.mesh = plane
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.y = y
	add_child(m)
	return m


func _box(material: StandardMaterial3D) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m
