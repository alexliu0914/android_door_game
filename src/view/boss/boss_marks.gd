class_name BossMarks
extends Node3D
## The boss's marks on the ground (P4-A): its shadow, which shrinks as it rises so a jump reads as
## height, and the warned landing circle of a jump: a translucent disc with a bright rim and an
## inner disc that fills up as the warning runs out, shown from the warning until the landing.
## Drawn after the translucent bullets (render_priority) so a storm of fire never hides them.
## A large army stands on the circle and hides the ground (phone round 1 of P4-A), so the rim and a
## faint tint are drawn again without the depth test, over the soldiers: the edge stays readable
## and the soldiers inside the circle look red.

const CIRCLE_COLOR := Color(1.0, 0.12, 0.08)
const RIM_COLOR := Color(1.0, 0.35, 0.1, 0.95)
const FILL_COLOR := Color(1.0, 0.2, 0.1)
const ALPHA_MIN := 0.2
const ALPHA_MAX := 0.5
const RIM_WIDTH := 0.14
const SHADOW_COLOR := Color(0.0, 0.0, 0.0, 0.4)
## Shadow size relative to the body's footprint, on the ground and at the top of a jump.
const SHADOW_GROUND := 1.15
const SHADOW_HIGH := 0.55
const PRIORITY := 1
## Over the soldiers: a pulsing rim and a faint red tint of everything inside the circle.
const OVERLAY_PRIORITY := 2
const OVERLAY_RIM_ALPHA := Vector2(0.55, 0.95)
const OVERLAY_TINT_ALPHA := 0.22

var circle: MeshInstance3D
var rim: MeshInstance3D
var fill: MeshInstance3D
var shadow: MeshInstance3D
var overlay_rim: MeshInstance3D
var overlay_tint: MeshInstance3D

var _circle_material: StandardMaterial3D
var _fill_material: StandardMaterial3D
var _shadow_material: StandardMaterial3D
var _overlay_rim_material: StandardMaterial3D


func _ready() -> void:
	_circle_material = _flat(CIRCLE_COLOR)
	circle = _disc(_circle_material, 0.035)
	_fill_material = _flat(FILL_COLOR)
	fill = _disc(_fill_material, 0.045)
	var torus := TorusMesh.new()
	torus.inner_radius = 1.0 - RIM_WIDTH
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 4
	rim = _mesh(torus, _flat(RIM_COLOR), 0.06)
	_overlay_rim_material = _overlay(RIM_COLOR)
	overlay_rim = _mesh(torus, _overlay_rim_material, 0.06)
	overlay_tint = _disc(_overlay(Color(CIRCLE_COLOR, OVERLAY_TINT_ALPHA)), 0.05)
	_shadow_material = _flat(SHADOW_COLOR)
	_shadow_material.render_priority = 0
	shadow = _disc(_shadow_material, 0.02)


## Places the marks for the boss drawn at (x, z), `lift` metres up, `urgency` through its warning.
func render(
	boss: BossReadout, x: float, z: float, lift: float, urgency: float, pulse: float
) -> void:
	shadow.visible = boss.active
	var jumping := (
		boss.active
		and boss.attack_kind == BossAttack.Kind.JUMP
		and (boss.state == BossSim.State.TELEGRAPH or boss.state == BossSim.State.JUMP)
	)
	circle.visible = jumping
	rim.visible = jumping
	fill.visible = jumping
	overlay_rim.visible = jumping
	overlay_tint.visible = jumping
	if not boss.active:
		return
	var high := clampf(lift / BossPose.JUMP_HEIGHT, 0.0, 1.0)
	var size := lerpf(SHADOW_GROUND, SHADOW_HIGH, high)
	# The disc has radius 1: half the footprint on each side.
	shadow.scale = Vector3(boss.width * 0.5 * size, 1.0, boss.depth * 0.5 * size)
	shadow.position = Vector3(x, shadow.position.y, z)
	_shadow_material.albedo_color = Color(SHADOW_COLOR, SHADOW_COLOR.a * (1.0 - 0.5 * high))
	if not jumping:
		return
	var r := boss.jump_radius
	var at := Vector3(boss.target_x, 0.0, boss.target_z)
	circle.scale = Vector3(r, 1.0, r)
	circle.position = at + Vector3.UP * circle.position.y
	rim.scale = Vector3(r, 0.15, r)
	rim.position = at + Vector3.UP * rim.position.y
	overlay_rim.scale = rim.scale
	overlay_rim.position = rim.position
	overlay_tint.scale = circle.scale
	overlay_tint.position = circle.position
	var glow := lerpf(OVERLAY_RIM_ALPHA.x, OVERLAY_RIM_ALPHA.y, maxf(urgency, pulse))
	_overlay_rim_material.albedo_color = Color(RIM_COLOR, glow)
	var filled := 1.0 if boss.state == BossSim.State.JUMP else urgency
	fill.scale = Vector3(r * filled, 1.0, r * filled)
	fill.position = at + Vector3.UP * fill.position.y
	var a := lerpf(ALPHA_MIN, ALPHA_MAX, maxf(urgency, pulse * 0.6))
	_circle_material.albedo_color = Color(CIRCLE_COLOR, a)
	_fill_material.albedo_color = Color(FILL_COLOR, lerpf(0.25, 0.55, filled))


func _disc(material: StandardMaterial3D, y: float) -> MeshInstance3D:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1.0
	cylinder.bottom_radius = 1.0
	cylinder.height = 0.01
	cylinder.radial_segments = 40
	cylinder.rings = 1
	return _mesh(cylinder, material, y)


func _mesh(shape: Mesh, material: StandardMaterial3D, y: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = shape
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.y = y
	m.visible = false
	add_child(m)
	return m


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	m.render_priority = PRIORITY
	return m


static func _overlay(color: Color) -> StandardMaterial3D:
	var m := _flat(color)
	m.no_depth_test = true
	m.render_priority = OVERLAY_PRIORITY
	return m
