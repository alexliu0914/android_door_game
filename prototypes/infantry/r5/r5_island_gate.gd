extends Node3D
## One row of two number gates of the island lane (P4-A6.0-R5-3): two glowing walls, their numbers
## and three steel posts. Texts and signs are the game's (GateText).

const SHADER := preload("res://prototypes/infantry/r5/shaders/env_gate.gdshader")
const POST_SHADER := preload("res://prototypes/infantry/r5/shaders/env_gate_posts.gdshader")
const HEIGHT := 2.7
const POST := 0.14
const MIDDLE_Y := 1.38
const GOOD := Color(0.05, 0.72, 0.28)
const GOOD_EDGE := Color(0.55, 1.0, 0.65)
const BAD := Color(0.9, 0.1, 0.1)
const BAD_EDGE := Color(1.0, 0.62, 0.56)
const FONT_SIZE := 160
## Letter height in metres, and the widest the text may be as a share of the panel.
const LETTERS := 1.75
const WIDEST := 0.9
const GLYPH_ASPECT := 0.62
const BOLD := 1.4

var labels: Array[Label3D] = []

var _panel := ShaderMaterial.new()
var _posts := ShaderMaterial.new()
var _width: float = 4.0
var _shown: Array = [[INF, INF], [-1, -1]]


func setup(posts: Mesh, half_lane: float) -> void:
	visible = false
	_width = half_lane - 2.0 * POST
	_posts.shader = POST_SHADER
	var frame := _mesh(posts, _posts, Vector3.ZERO)
	# The posts are modelled for a 9 m lane.
	frame.scale.x = half_lane / 4.5
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = BOLD
	_panel.shader = SHADER
	var size := Vector2(2.0 * (half_lane - POST), HEIGHT)
	_panel.set_shader_parameter("size", size)
	_panel.set_shader_parameter("gap", 2.0 * POST)
	var quad := QuadMesh.new()
	quad.size = size
	_mesh(quad, _panel, Vector3(0.0, HEIGHT * 0.5, 0.0))
	for x: float in [-half_lane * 0.5, half_lane * 0.5]:
		labels.append(_label(font, Vector3(x, MIDDLE_Y, 0.06)))


func show_row(z: float, values: Array, kinds: Array) -> void:
	position.z = z
	visible = true
	if _shown == [values, kinds]:
		return
	_shown = [values.duplicate(), kinds.duplicate()]
	for side in 2:
		var good := GateText.is_positive(kinds[side], values[side])
		var where := "left" if side == 0 else "right"
		_panel.set_shader_parameter("tint_" + where, GOOD if good else BAD)
		_panel.set_shader_parameter("edge_" + where, GOOD_EDGE if good else BAD_EDGE)
		_posts.set_shader_parameter("lamp_" + where, GOOD_EDGE if good else BAD_EDGE)
		var text := GateText.value_text(kinds[side], values[side])
		var letters := minf(LETTERS, _width * WIDEST / (text.length() * GLYPH_ASPECT))
		labels[side].text = text
		labels[side].pixel_size = letters / FONT_SIZE
		labels[side].outline_modulate = (GOOD if good else BAD).darkened(0.62)


func _mesh(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _label(font: Font, at: Vector3) -> Label3D:
	var label := Label3D.new()
	label.font = font
	label.font_size = FONT_SIZE
	label.outline_size = 12
	label.shaded = false
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	label.render_priority = 2
	# Always on top, as in the game: a volley in front must not hide the number.
	label.no_depth_test = true
	label.position = at
	add_child(label)
	return label
