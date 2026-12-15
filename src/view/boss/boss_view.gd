class_name BossView
extends Node3D
## The boss and its warning (P3-3, GAME_DESIGN.md 7). There is only ever one boss, so it is one
## body mesh, one name label and one ground strip, created once and shown or hidden. The body is
## interpolated between the last two sim steps like every entity. While the boss telegraphs a
## charge, a translucent red strip marks the warned lane from the boss to past the squad; it
## pulses faster and brightens as the warning runs out.

const HEIGHT := 2.6
## The strip reaches this far behind the squad's front row, past a deep formation's last row.
const STRIP_REAR_Z := 12.0
const STRIP_COLOR := Color(1.0, 0.12, 0.08)
const STRIP_ALPHA_MIN := 0.22
const STRIP_ALPHA_MAX := 0.6
const BODY_COLOR := Color(0.45, 0.2, 0.62)
const FLASH_COLOR := Color(1.0, 1.0, 1.0)
const HIT_FLASH_SECONDS := 0.05
const BIG_FLASH_SECONDS := 0.18

var body: MeshInstance3D
var strip: MeshInstance3D
var name_label: Label3D

var _body_material: StandardMaterial3D
var _strip_material: StandardMaterial3D
var _flash_left: float = 0.0
var _flash_length: float = HIT_FLASH_SECONDS
var _shown_flash: float = -1.0
var _clock: float = 0.0
var _warn_total: float = 1.0
var _shown_label: String = ""


func _ready() -> void:
	_body_material = StandardMaterial3D.new()
	_body_material.albedo_color = BODY_COLOR
	body = MeshInstance3D.new()
	body.mesh = BoxMesh.new()
	body.material_override = _body_material
	body.visible = false
	add_child(body)
	_strip_material = StandardMaterial3D.new()
	_strip_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_strip_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_strip_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_strip_material.albedo_color = STRIP_COLOR
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	strip = MeshInstance3D.new()
	strip.mesh = plane
	strip.material_override = _strip_material
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strip.visible = false
	add_child(strip)
	name_label = Label3D.new()
	name_label.font_size = 96
	name_label.outline_size = 16
	name_label.pixel_size = 0.008
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.shaded = false
	name_label.visible = false
	add_child(name_label)


func render(w: SimWorld, alpha: float) -> void:
	var boss := w.boss
	body.visible = boss.active
	name_label.visible = boss.active
	if not boss.active:
		strip.visible = false
		return
	var x := lerpf(boss.prev_x, boss.x, alpha)
	var z := lerpf(boss.prev_z, boss.z, alpha)
	body.scale = Vector3(boss.width, HEIGHT, boss.depth)
	body.position = Vector3(x, HEIGHT * 0.5, z)
	if boss.label != _shown_label:
		_shown_label = boss.label
		name_label.text = _shown_label
	name_label.position = Vector3(x, HEIGHT + 0.7, z)
	_render_strip(boss, z)


## A new warning of `seconds`; the strip's pulse speeds up over that time.
func telegraph_started(seconds: float) -> void:
	_warn_total = maxf(seconds, 0.01)


## A bullet hit at (x, z): flash the body if it hit the boss rather than something else.
func hit_at(x: float, z: float, w: SimWorld) -> void:
	var boss := w.boss
	if not boss.active:
		return
	if absf(x - boss.x) <= boss.width * 0.5 + 0.3 and absf(z - boss.z) <= boss.depth * 0.5 + 0.6:
		flash(HIT_FLASH_SECONDS)


func flash(seconds: float = BIG_FLASH_SECONDS) -> void:
	if seconds >= _flash_left:
		_flash_left = seconds
		_flash_length = seconds


## Advances the flash and the strip's pulse; call once per frame.
func tick(delta: float) -> void:
	_clock += delta
	_flash_left = maxf(_flash_left - delta, 0.0)
	var f := _flash_left / _flash_length if _flash_left > 0.0 else 0.0
	if f != _shown_flash:
		_shown_flash = f
		_body_material.albedo_color = BODY_COLOR.lerp(FLASH_COLOR, f)


func _render_strip(boss: BossReadout, boss_z: float) -> void:
	strip.visible = boss.state == BossSim.State.TELEGRAPH
	if not strip.visible:
		return
	var front := boss_z + boss.depth * 0.5
	var length := maxf(STRIP_REAR_Z - front, 0.1)
	strip.scale = Vector3(boss.strip_width, 1.0, length)
	strip.position = Vector3(boss.target_x, 0.03, front + length * 0.5)
	var urgency := 1.0 - clampf(boss.telegraph_left / _warn_total, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_clock * TAU * lerpf(2.0, 8.0, urgency))
	var a := lerpf(STRIP_ALPHA_MIN, STRIP_ALPHA_MAX, maxf(urgency, pulse * 0.6))
	_strip_material.albedo_color = Color(STRIP_COLOR, a)
