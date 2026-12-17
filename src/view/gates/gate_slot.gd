class_name GateSlot
extends Node3D
## One pooled gate on screen: a translucent wall with a big value label and a caption. The
## view moves it every frame but only touches text and material when something changed, so a
## gate costs almost nothing while it scrolls. Growth gates get a gold frame and a progress bar.
## A sealed gate (P3-8) is a dark steel wall with a bar of the seal's hit points left, until the
## seal breaks and it looks like the plain gate it became.

const HEIGHT := 3.0
const FONT_SIZE := 128
## Glyph box height as a share of the font size; the text is sized from the character count
## because Label3D only knows its width a frame after the text changed.
const GLYPH_ASPECT := 0.62
## Largest letter height in metres, whatever the gate width.
const MAX_EM := 1.25
## Caption letters at most this share of MAX_EM: big enough for "MAX +80" on a third of the lane
## (P4-A1.5), small enough to stay below the value.
const CAPTION_EM := 0.75
const POSITIVE := Color(0.15, 0.45, 1.0, 0.42)
const POSITIVE_EDGE := Color(0.65, 0.88, 1.0)
const NEGATIVE := Color(1.0, 0.2, 0.2, 0.42)
const NEGATIVE_EDGE := Color(1.0, 0.65, 0.6)
const GROWTH_EDGE := Color(1.0, 0.85, 0.25)
const SEALED := Color(0.16, 0.17, 0.21, 0.8)
const SEALED_EDGE := Color(0.72, 0.74, 0.8)
const SEAL_BAR := Color(1.0, 0.45, 0.2)
const PLAIN_BAR := Color(1.0, 0.85, 0.25)
## The reward still shows through the seal, dimmed.
const SEALED_TEXT := Color(0.75, 0.75, 0.8)
const POP_SECONDS := 0.22
const POP_SCALE := 0.3

var value_label: Label3D
var caption_label: Label3D
## Name of the unit a UNIT gate adds, set before show_gate.
var unit_label: String = ""
## Set before show_gate (P4-A1.5): soldiers the gate gives now and when full (NAN for bonuses),
## whether a multiplier is past the field it counts, and whether a growth gate already beats the
## row's comparable safe gate (its gold frame).
var gain: float = NAN
var max_gain: float = NAN
var capped: bool = false
var beats_safe: bool = false

var _shown_unit_label: String = ""
var _shown_gain: float = NAN
var _shown_max: float = NAN
var _shown_capped: bool = false
var _shown_beats: bool = false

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
# Seal hit points left as a fraction, or -1 for an open gate.
var _seal: float = -1.0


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


## progress, how far up its ladder the gate stands, is only used by growth gates. seal is the
## seal's hit points left as a fraction, or -1 when the gate is open.
func show_gate(
	row: int,
	kind: int,
	value: float,
	growth: bool,
	span: Vector2,
	z: float,
	progress: float,
	seal: float = -1.0
) -> void:
	_follow(row, span.x, growth and progress >= 1.0 and _progress < 1.0)
	var width := maxf(span.y - span.x - 0.12, 0.5)
	var look_changed := (
		width != _width
		or growth != _growth
		or GateText.is_positive(kind, value) != GateText.is_positive(_kind, _value)
		or (growth and progress != _progress)
		or seal != _seal
		or beats_safe != _shown_beats
	)
	var text_changed := (
		kind != _kind
		or value != _value
		or growth != _growth
		or width != _width
		or unit_label != _shown_unit_label
		or (seal >= 0.0) != (_seal >= 0.0)
		or not _same(gain, _shown_gain)
		or not _same(max_gain, _shown_max)
		or capped != _shown_capped
	)
	_kind = kind
	_value = value
	_growth = growth
	_width = width
	_progress = progress
	_seal = seal
	_shown_beats = beats_safe
	if look_changed:
		_apply_look()
	if text_changed:
		_apply_text()
	position = Vector3((span.x + span.y) * 0.5, 0.0, z)
	visible = true


## A new gate in this slot starts without a running pop; the same gate filling up just now gets
## a short flash and bump (P4-A1.5).
func _follow(row: int, x_min: float, filled_now: bool) -> void:
	if row != _row or x_min != _x_min:
		_row = row
		_x_min = x_min
		_pop = 0.0
	elif filled_now:
		pop()


func pop() -> void:
	_pop = 1.0


## Advances the pop animation; call once per frame.
func tick(delta: float) -> void:
	_pop = maxf(_pop - delta / POP_SECONDS, 0.0)
	scale = Vector3.ONE * (1.0 + POP_SCALE * _pop * _pop)
	_material.set_shader_parameter("glow", _pop)


## Whether the slot shows a gate that is still sealed.
func is_sealed() -> bool:
	return visible and _seal >= 0.0


func _apply_look() -> void:
	var positive := GateText.is_positive(_kind, _value)
	var sealed := _seal >= 0.0
	_panel.scale = Vector3(_width, HEIGHT, 1.0)
	_material.set_shader_parameter("size", Vector2(_width, HEIGHT))
	var tint := POSITIVE if positive else NEGATIVE
	var edge := POSITIVE_EDGE if positive else NEGATIVE_EDGE
	var bar := _progress if _growth else -1.0
	# Gold only while the gate beats what the row's safe gate gives (P4-A1.5).
	if _growth and beats_safe:
		edge = GROWTH_EDGE
	if sealed:
		tint = SEALED
		edge = SEALED_EDGE
		bar = _seal
	_material.set_shader_parameter("tint", tint)
	_material.set_shader_parameter("edge_color", edge)
	_material.set_shader_parameter("border", 0.16 if _growth or sealed else 0.07)
	_material.set_shader_parameter("progress", bar)
	_material.set_shader_parameter("bar_color", SEAL_BAR if sealed else PLAIN_BAR)


func _apply_text() -> void:
	_shown_gain = gain
	_shown_max = max_gain
	_shown_capped = capped
	var value := GateText.value_text(_kind, _value)
	var extra := ""
	if _kind == GateEffect.Kind.MULTIPLY and not _growth:
		var texts := GateText.multiply_texts(_value, gain, capped)
		value = texts[0]
		extra = texts[1]
	value_label.text = value
	value_label.pixel_size = _pixel_size(value.length(), MAX_EM)
	_shown_unit_label = unit_label
	var sealed := _seal >= 0.0
	value_label.modulate = SEALED_TEXT if sealed else Color.WHITE
	var top := max_gain if _growth else NAN
	var caption := GateText.caption_text(_kind, _growth, unit_label, sealed, top, extra)
	caption_label.text = caption
	caption_label.visible = not caption.is_empty()
	caption_label.pixel_size = _pixel_size(caption.length(), MAX_EM * CAPTION_EM)


static func _same(a: float, b: float) -> bool:
	return a == b or (is_nan(a) and is_nan(b))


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
	# Always on top: a dense volley in front must not hide the number being shot up (D24).
	label.no_depth_test = true
	label.position = Vector3(0.0, y, 0.03)
	add_child(label)
	return label
