extends "res://prototypes/infantry/r5/r5_lane_base.gd"
## Environment A: the lane as the game draws it today (scenes/battle.tscn and view/battle_view.gd):
## flat colours, one sun, no shadows, and grey marks that scroll with the world. The values of
## the scene are copied, because the scene itself cannot be opened without the game's app node.

const SKY := Color(0.55, 0.74, 0.9)
const AMBIENT := Color(0.75, 0.78, 0.85)
const AMBIENT_ENERGY := 0.5
const LANE := Color(0.33, 0.37, 0.43)
const GROUND := Color(0.36, 0.52, 0.33)
const MARK := Color(0.4, 0.44, 0.5)
const SUN_BASIS := Basis(Vector3.RIGHT, Vector3(0.0, 0.5, -0.866025), Vector3(0.0, 0.866025, 0.5))

var _marks: MultiMeshInstance3D


func _make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = AMBIENT_ENERGY
	return env


func _make_sun() -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.transform = Transform3D(SUN_BASIS, Vector3(0.0, 10.0, 0.0))
	return light


func _build_scenery() -> void:
	add_child(_plane(Vector2(240.0, 200.0), -0.02, GROUND))
	add_child(_plane(Vector2(battle.lane_width, 200.0), 0.0, LANE))
	_marks = _make_marks()
	add_child(_marks)


func _place_road() -> void:
	_marks.position.z = fposmod(scroll, BattleView.MARK_SPACING)


static func _plane(size: Vector2, y: float, color: Color) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(0.0, y, -80.0)
	return node


func _make_marks() -> MultiMeshInstance3D:
	var mark := BoxMesh.new()
	mark.size = Vector3(battle.lane_width - 2.0 * BattleView.MARK_MARGIN, 0.02, 0.25)
	var material := StandardMaterial3D.new()
	material.albedo_color = MARK
	mark.material = material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = BattleView.MARK_COUNT
	mm.mesh = mark
	for i in BattleView.MARK_COUNT:
		var at := Vector3(0.0, 0.01, 10.0 - i * BattleView.MARK_SPACING)
		mm.set_instance_transform(i, Transform3D(Basis(), at))
	var node := MultiMeshInstance3D.new()
	node.name = "Marks"
	node.multimesh = mm
	return node
