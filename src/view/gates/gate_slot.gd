class_name GateSlot
extends Node3D
## One pooled gate on screen: a translucent wall with a big value label and a caption. The
## view moves it every frame but only touches text and material when something changed, so a
## gate costs almost nothing while it scrolls. Growth gates get a gold frame and a progress bar.

const HEIGHT := 3.0
const FONT_SIZE := 128
## Glyph box height as a share of the font size; the text is sized from the character count
## because Label3D only knows its width a frame after the text changed.
const GLYPH_ASPECT := 0.62
## Largest letter height in metres, whatever the gate width.
const MAX_EM := 1.25
const POSITIVE := Color(0.15, 0.45, 1.0, 0.42)
const POSITIVE_EDGE := Color(0.65, 0.88, 1.0)
const NEGATIVE := Color(1.0, 0.2, 0.2, 0.42)
const NEGATIVE_EDGE := Color(1.0, 0.65, 0.6)
const GROWTH_EDGE := Color(1.0, 0.85, 0.25)
const POP_SECONDS := 0.22
const POP_SCALE := 0.3

var value_label: Label3D
var caption_label: Label3D
## Name of the unit a UNIT gate adds, set before show_gate.
var unit_label: String = ""
var _shown_unit_label: String = ""

var _panel: MeshInstance3D
var _material: ShaderMaterial
var _pop: float = 0.0
# Which gate the slot shows (its row and left edge): slots follow store indices, so after a row is
# passed the next row's gates move into them, and must not inherit a running pop.
var _row: int = -1
var _x_min: float = INF
# What the panel and labels currently show; compared first so a scrolling gate does no work.
var _kind: int = -1
var _value: float = 0.0
var _growth: bool = false
var _width: float = 0.0
var _progress: float = -2.0


func _init() -> void:
	_material = ShaderMaterial.new()
	_material.shader = preload("res://assets/shaders/gate_panel.gdshader")
	_panel = MeshInstance3D.new()
	_panel.mesh = QuadMesh.new()
	_panel.material_override = _material
	_panel.position.y = HEIGHT * 0.5
	add_child(_panel)
	value_label = _make_label(FONT_SIZE, 1.9, 3)
	caption_label = _make_label(FONT_SIZE / 2, 0.88, 3)
	visible = false


## progress, how far up its ladder the gate stands, is only used by growth gates.
func show_gate(
	row: int, kind: int, value: float, growth: bool, span: Vector2, z: float, progress: float
) -> void:
	if row != _row or span.x != _x_min:
		_row = row
		_x_min = span.x
		_pop = 0.0
	var width := maxf(span.y - span.x - 0.12, 0.5)
	var look_changed := (
		width != _width
		or growth != _growth
		or GateText.is_positive(kind, value) != GateText.is_positive(_kind, _value)
		or (growth and progress != _progress)
	)
	var text_changed := (
		kind != _kind
		or value != _value
		or growth != _growth
		or width != _width
		or unit_label != _shown_unit_label
	)
	_kind = kind
	_value = value
	_growth = growth
	_width = width
	_progress = progress
	if look_changed:
		_apply_look()
	if text_changed:
		_apply_text()
	position = Vector3((span.x + span.y) * 0.5, 0.0, z)
	visible = true


func pop() -> void:
	_pop = 1.0


## Advances the pop animation; call once per frame.
func tick(delta: float) -> void:
	_pop = maxf(_pop - delta / POP_SECONDS, 0.0)
	scale = Vector3.ONE * (1.0 + POP_SCALE * _pop * _pop)
	_material.set_shader_parameter("glow", _pop)


func _apply_look() -> void:
	var positive := GateText.is_positive(_kind, _value)
	_panel.scale = Vector3(_width, HEIGHT, 1.0)
	_material.set_shader_parameter("size", Vector2(_width, HEIGHT))
	_material.set_shader_parameter("tint", POSITIVE if positive else NEGATIVE)
	var edge := POSITIVE_EDGE if positive else NEGATIVE_EDGE
	_material.set_shader_parameter("edge_color", GROWTH_EDGE if _growth else edge)
	_material.set_shader_parameter("border", 0.16 if _growth else 0.07)
	_material.set_shader_parameter("progress", _progress if _growth else -1.0)


func _apply_text() -> void:
	var value := GateText.value_text(_kind, _value)
	value_label.text = value
	value_label.pixel_size = _pixel_size(value.length(), MAX_EM)
	_shown_unit_label = unit_label
	var caption := GateText.caption_text(_kind, _growth, unit_label)
	caption_label.text = caption
	caption_label.visible = not caption.is_empty()
	caption_label.pixel_size = _pixel_size(caption.length(), MAX_EM * 0.6)


func _pixel_size(chars: int, max_em: float) -> float:
	var em := minf(max_em, _width * 0.92 / (maxf(chars, 1) * GLYPH_ASPECT))
	return em / float(FONT_SIZE)


func _make_label(font_size: int, y: float, outline: int) -> Label3D:
	var label := Label3D.new()
	label.font_size = font_size
	label.outline_size = font_size / 8 * outline / 2
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.shaded = false
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	label.render_priority = 2
	label.position = Vector3(0.0, y, 0.03)
	add_child(label)
	return label
