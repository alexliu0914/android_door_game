class_name CrateSlot
extends Node3D
## One pooled supply crate on screen (P3-9): a box, a health bar above it and a label with the
## reward. Label3D text is English and symbols only (no CJK font in CI, see the gate text test).
## Text, colour and bar only change when what they show changes.

const HEIGHT := 0.9
const BAR_HEIGHT := 0.14
const BAR_Y := HEIGHT + 0.25
const COLORS := {
	CrateReward.Kind.COUNT: Color(0.3, 0.6, 1.0),
	CrateReward.Kind.SPD: Color(0.35, 0.9, 0.45),
	CrateReward.Kind.ATK: Color(1.0, 0.45, 0.3),
	CrateReward.Kind.WEAPON: Color(1.0, 0.8, 0.2),
	CrateReward.Kind.NONE: Color(0.62, 0.45, 0.25),
}
const WOOD := Color(0.62, 0.45, 0.25)
const BAR_BACK := Color(0.08, 0.08, 0.1)

var label: Label3D

var _box: MeshInstance3D
var _bar_back: MeshInstance3D
var _bar_fill: MeshInstance3D
var _box_material: StandardMaterial3D
var _fill_material: StandardMaterial3D
var _reward: int = -1
var _amount: float = NAN
var _fill: float = -1.0
var _width: float = 0.0


func _init() -> void:
	_box_material = StandardMaterial3D.new()
	_box_material.albedo_color = WOOD
	_box = _mesh(BoxMesh.new(), _box_material)
	_box.position.y = HEIGHT * 0.5
	_bar_back = _mesh(BoxMesh.new(), _unshaded(BAR_BACK))
	_fill_material = _unshaded(Color.WHITE)
	_bar_fill = _mesh(BoxMesh.new(), _fill_material)
	label = Label3D.new()
	label.font_size = 96
	label.outline_size = 16
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.shaded = false
	label.render_priority = 2
	label.position.y = BAR_Y + 0.45
	add_child(label)
	visible = false


## What a barrel says: "+5" soldiers, "SPD +50%", "ATK +50%", "GUN UP", or nothing.
static func reward_text(reward: int, amount: float) -> String:
	match reward:
		CrateReward.Kind.WEAPON:
			return "GUN UP"
		CrateReward.Kind.NONE:
			return ""
		CrateReward.Kind.SPD:
			return "SPD +" + TextFormat.percent(amount)
		CrateReward.Kind.ATK:
			return "ATK +" + TextFormat.percent(amount)
	return TextFormat.signed_count(amount)


func show_crate(
	x: float, z: float, size: Vector2, hp_fraction: float, reward: int, amount: float
) -> void:
	if size.x != _width:
		_width = size.x
		_box.scale = Vector3(size.x, HEIGHT, size.y)
		_bar_back.scale = Vector3(size.x, BAR_HEIGHT, 0.04)
		_bar_back.position = Vector3(0.0, BAR_Y, 0.0)
		_fill = -1.0
	if reward != _reward or amount != _amount:
		_reward = reward
		_amount = amount
		var color: Color = COLORS.get(reward, Color.WHITE)
		label.text = reward_text(reward, amount)
		label.modulate = color
		_fill_material.albedo_color = color
	var f := clampf(hp_fraction, 0.0, 1.0)
	if f != _fill:
		_fill = f
		_bar_fill.visible = f > 0.0
		_bar_fill.scale = Vector3(maxf(_width * f, 0.001), BAR_HEIGHT * 0.8, 0.05)
		_bar_fill.position = Vector3(-_width * 0.5 * (1.0 - f), BAR_Y, 0.01)
	position = Vector3(x, 0.0, z)
	visible = true


func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	(mesh as BoxMesh).size = Vector3.ONE
	node.mesh = mesh
	node.material_override = material
	add_child(node)
	return node


static func _unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m
