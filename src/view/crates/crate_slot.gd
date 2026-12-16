class_name CrateSlot
extends Node3D
## One pooled barrel on screen (P3-13): a warm wooden body as wide as the barrel, two dark iron
## hoops, a health bar and a label. An explosive barrel (P3-17) is red with yellow hazard bands
## and glows a little. A barrel with a reward says what it gives ("+12", "GUN UP", "SPD +50%");
## a plain one shows the hit points left, for the early "how many shots" call. Label3D text is
## English, digits and symbols only (no CJK font in CI, see the gate text test). Text, colours and
## bar only change when what they show changes.

const HEIGHT := 0.9
const BAR_HEIGHT := 0.14
const BAR_Y := HEIGHT + 0.25
## Visible seam between neighbours in a row, so a row reads as separate barrels. Smaller than a
## soldier, like the sim's gap.
const SEAM := 0.08
const HOOP_Y: Array[float] = [0.2, 0.7]
const COLORS := {
	CrateReward.Kind.COUNT: Color(0.3, 0.6, 1.0),
	CrateReward.Kind.SPD: Color(0.35, 0.9, 0.45),
	CrateReward.Kind.ATK: Color(1.0, 0.45, 0.3),
	CrateReward.Kind.WEAPON: Color(1.0, 0.8, 0.2),
	CrateReward.Kind.NONE: Color(0.62, 0.45, 0.25),
}
const WOOD := Color(0.62, 0.42, 0.22)
const IRON := Color(0.22, 0.17, 0.13)
const EXPLOSIVE := Color(0.85, 0.12, 0.08)
const HAZARD := Color(1.0, 0.82, 0.1)
const HP_TEXT := Color(1.0, 1.0, 1.0)
const BAR_BACK := Color(0.08, 0.08, 0.1)

var label: Label3D

var _box: MeshInstance3D
var _hoops: Array[MeshInstance3D] = []
var _bar_back: MeshInstance3D
var _bar_fill: MeshInstance3D
var _box_material: StandardMaterial3D
var _hoop_material: StandardMaterial3D
var _fill_material: StandardMaterial3D
var _reward: int = -1
var _amount: float = NAN
var _hp_shown: int = -1
var _explosive: int = -1
var _fill: float = -1.0
var _width: float = 0.0


func _init() -> void:
	_box_material = StandardMaterial3D.new()
	_box_material.albedo_color = WOOD
	_box = _mesh(BoxMesh.new(), _box_material)
	_box.position.y = HEIGHT * 0.5
	_hoop_material = StandardMaterial3D.new()
	_hoop_material.albedo_color = IRON
	for y in HOOP_Y:
		var hoop := _mesh(BoxMesh.new(), _hoop_material)
		hoop.position.y = y
		_hoops.append(hoop)
	_bar_back = _mesh(BoxMesh.new(), _unshaded(BAR_BACK))
	_fill_material = _unshaded(Color.WHITE)
	_bar_fill = _mesh(BoxMesh.new(), _fill_material)
	label = Label3D.new()
	label.font_size = 96
	label.outline_size = 20
	label.pixel_size = 0.0065
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.shaded = false
	label.render_priority = 2
	# Always on top, like the gate numbers: the volley must not hide how many shots are left.
	label.no_depth_test = true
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


## size is the barrel's (width, depth); hp and max_hp its hit points.
func show_crate(
	x: float,
	z: float,
	size: Vector2,
	hp: float,
	max_hp: float,
	reward: int,
	amount: float,
	explosive: bool
) -> void:
	if size.x != _width:
		_resize(size)
	if int(explosive) != _explosive:
		_explosive = int(explosive)
		_apply_body()
	if reward != _reward or amount != _amount:
		_reward = reward
		_amount = amount
		_hp_shown = -1
		_fill_material.albedo_color = COLORS.get(reward, Color.WHITE)
		_apply_text(hp)
	elif reward == CrateReward.Kind.NONE and ceili(hp) != _hp_shown:
		_apply_text(hp)
	_apply_bar(hp / max_hp if max_hp > 0.0 else 0.0)
	position = Vector3(x, 0.0, z)
	visible = true


## The body's size in metres, for tests.
func body_size() -> Vector3:
	return _box.scale


func is_explosive() -> bool:
	return _explosive == 1


func _resize(size: Vector2) -> void:
	_width = size.x
	var body := maxf(size.x - SEAM, 0.1)
	_box.scale = Vector3(body, HEIGHT, size.y)
	for hoop in _hoops:
		hoop.scale = Vector3(body + 0.04, 0.1, size.y + 0.04)
	_bar_back.scale = Vector3(body, BAR_HEIGHT, 0.04)
	_bar_back.position = Vector3(0.0, BAR_Y, 0.0)
	_fill = -1.0


func _apply_body() -> void:
	var hot := _explosive == 1
	_box_material.albedo_color = EXPLOSIVE if hot else WOOD
	_box_material.emission_enabled = hot
	_box_material.emission = EXPLOSIVE * 0.35
	_hoop_material.albedo_color = HAZARD if hot else IRON
	_hoop_material.emission_enabled = hot
	_hoop_material.emission = HAZARD * 0.4


func _apply_text(hp: float) -> void:
	if _reward == CrateReward.Kind.NONE:
		_hp_shown = ceili(hp)
		label.text = str(_hp_shown)
		label.modulate = HP_TEXT
		return
	label.text = reward_text(_reward, _amount)
	label.modulate = COLORS.get(_reward, Color.WHITE)


func _apply_bar(hp_fraction: float) -> void:
	var f := clampf(hp_fraction, 0.0, 1.0)
	if f == _fill:
		return
	_fill = f
	var body := _bar_back.scale.x
	_bar_fill.visible = f > 0.0
	_bar_fill.scale = Vector3(maxf(body * f, 0.001), BAR_HEIGHT * 0.8, 0.05)
	_bar_fill.position = Vector3(-body * 0.5 * (1.0 - f), BAR_Y, 0.01)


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
