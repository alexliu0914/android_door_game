class_name BossView
extends Node3D
## The boss and its warning (P3-3, GAME_DESIGN.md 7). There is only ever one boss, so it is one
## body mesh, one name label and one ground strip, created once and shown or hidden. The body is
## interpolated between the last two sim steps like every entity. While the boss telegraphs a
## charge, a translucent red strip marks the warned lane from the boss to past the squad; it
## pulses faster and brightens as the warning runs out. D24: drawn bigger than its hit box with a
## head and glowing eyes, it reddens while it winds up a charge, bright edges mark the strip, and
## each hit squashes it a little. P4-A: the body is posed by BossPose (stomping, leaning into a
## strafe, pressing down before a charge, crouching and arcing through a jump) on a rig node,
## and BossMarks draws its shadow and a jump's landing circle. Warnings draw over the bullets.
## P4-A2: SmashMark draws the smash's rectangle; the body darkens to a deep red as the boss rages
## (its health phases, then the time pressure) and a core on its chest glows and pulses.

const HEIGHT := 3.4
## How much wider the body is drawn than the hit box the sim uses.
const DRAW_WIDEN := 1.15
const HEAD_SIZE := Vector3(0.45, 0.32, 0.55)
const EYE_COLOR := Color(1.0, 0.85, 0.2)
const EYE_WARN_COLOR := Color(1.0, 0.1, 0.05)
const WARN_BODY := Color(0.85, 0.12, 0.1)
const EDGE_COLOR := Color(1.0, 0.35, 0.1, 0.9)
const EDGE_WIDTH := 0.12
const PUNCH_SECONDS := 0.08
const PUNCH_SQUASH := 0.06
## The strip reaches this far behind the squad's front row, past a deep formation's last row.
const STRIP_REAR_Z := 12.0
const STRIP_COLOR := Color(1.0, 0.12, 0.08)
const STRIP_ALPHA_MIN := 0.22
const STRIP_ALPHA_MAX := 0.6
const BODY_COLOR := Color(0.45, 0.2, 0.62)
const FLASH_COLOR := Color(1.0, 1.0, 1.0)
const HIT_FLASH_SECONDS := 0.05
const BIG_FLASH_SECONDS := 0.18
## How far a bullet hit whitens the body (P4-A2): a whole army hits it every frame, and a full
## white flash per hit kept it white and hid its rage colours. Phase changes still flash fully.
const HIT_FLASH_STRENGTH := 0.3
## Rage (P4-A2): how far each health phase darkens the body (normal, 激怒, 狂暴); the time pressure
## takes it the rest of the way.
const PHASE_RAGE: Array[float] = [0.0, 0.45, 0.8]
const RAGE_BODY := Color(0.42, 0.04, 0.06)
const EYE_RAGE_COLOR := Color(1.0, 0.3, 0.05)
const CORE_COLOR := Color(1.0, 0.35, 0.1)
const CORE_SIZE := Vector3(0.22, 0.16, 0.05)

var rig: Node3D
var body: MeshInstance3D
var strip: MeshInstance3D
var marks: BossMarks
var smash_mark: SmashMark
var core: MeshInstance3D
var name_label: Label3D
var head: MeshInstance3D
var eyes: Array[MeshInstance3D] = []
var edges: Array[MeshInstance3D] = []

var _body_material: StandardMaterial3D
var _strip_material: StandardMaterial3D
var _flash_left: float = 0.0
var _flash_length: float = HIT_FLASH_SECONDS
var _flash_strength: float = 1.0
var _shown_flash: float = -1.0
var _clock: float = 0.0
var _shown_label: String = ""
var _eye_material: StandardMaterial3D
var _punch_left: float = 0.0
var _warn_urgency: float = 0.0
var _pulse: float = 0.0
## 0 calm .. 1 fully enraged, from the last render.
var _rage: float = 0.0
var _core_material: StandardMaterial3D


func _ready() -> void:
	_body_material = StandardMaterial3D.new()
	_body_material.albedo_color = BODY_COLOR
	rig = Node3D.new()
	add_child(rig)
	body = MeshInstance3D.new()
	body.mesh = BoxMesh.new()
	body.material_override = _body_material
	body.visible = false
	rig.add_child(body)
	marks = BossMarks.new()
	add_child(marks)
	smash_mark = SmashMark.new()
	add_child(smash_mark)
	_strip_material = StandardMaterial3D.new()
	_strip_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_strip_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_strip_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_strip_material.albedo_color = STRIP_COLOR
	_strip_material.render_priority = BossMarks.PRIORITY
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
	name_label.no_depth_test = true
	name_label.visible = false
	add_child(name_label)
	_make_head()


## A head and two eyes on the body, and the two bright edges of the warning strip.
func _make_head() -> void:
	head = MeshInstance3D.new()
	head.mesh = BoxMesh.new()
	head.material_override = _body_material
	head.visible = false
	rig.add_child(head)
	_eye_material = StandardMaterial3D.new()
	_eye_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_eye_material.albedo_color = EYE_COLOR
	for k in 2:
		var eye := MeshInstance3D.new()
		eye.mesh = BoxMesh.new()
		eye.material_override = _eye_material
		eye.visible = false
		rig.add_child(eye)
		eyes.append(eye)
	_core_material = StandardMaterial3D.new()
	_core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_material.albedo_color = CORE_COLOR
	core = MeshInstance3D.new()
	core.mesh = BoxMesh.new()
	core.material_override = _core_material
	core.visible = false
	rig.add_child(core)
	var edge_material := StandardMaterial3D.new()
	edge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	edge_material.albedo_color = EDGE_COLOR
	edge_material.render_priority = BossMarks.PRIORITY
	for k in 2:
		var edge := MeshInstance3D.new()
		edge.mesh = BoxMesh.new()
		edge.material_override = edge_material
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		edge.visible = false
		add_child(edge)
		edges.append(edge)


func render(w: SimWorld, alpha: float) -> void:
	var boss := w.boss
	body.visible = boss.active
	name_label.visible = boss.active
	head.visible = boss.active
	for eye in eyes:
		eye.visible = boss.active
	_rage = rage_of(boss)
	core.visible = boss.active and _rage > 0.0
	if not boss.active:
		strip.visible = false
		for edge in edges:
			edge.visible = false
		marks.render(boss, 0.0, 0.0, 0.0, 0.0, 0.0)
		smash_mark.render(boss, 0.0, 0.0)
		return
	var x := lerpf(boss.prev_x, boss.x, alpha)
	var z := lerpf(boss.prev_z, boss.z, alpha)
	var speed := Vector2(boss.x - boss.prev_x, boss.z - boss.prev_z).length() / SimWorld.DT
	var pose := BossPose.of(boss, speed, _clock)
	_warn_urgency = pose.urgency
	var squash := pose.squash + PUNCH_SQUASH * (_punch_left / PUNCH_SECONDS)
	rig.position = Vector3(x, pose.lift, z)
	rig.rotation = Vector3(pose.pitch, 0.0, pose.roll)
	rig.scale = Vector3(1.0 + squash * 0.5, 1.0 - squash, 1.0 + squash * 0.5)
	var width := boss.width * DRAW_WIDEN
	body.scale = Vector3(width, HEIGHT, boss.depth)
	body.position = Vector3(0.0, HEIGHT * 0.5, 0.0)
	_place_head(width, HEIGHT, boss.depth)
	if boss.label != _shown_label:
		_shown_label = boss.label
		name_label.text = _shown_label
	var top := HEIGHT * (1.0 - squash) * (1.0 + HEAD_SIZE.y)
	name_label.position = Vector3(x, pose.lift + top + 0.6, z)
	_render_strip(boss, z)
	marks.render(boss, x, z, pose.lift, pose.urgency, _pulse)
	smash_mark.render(boss, pose.urgency, _pulse)


## 0..1: how enraged the boss looks, from its health phase and the time pressure.
static func rage_of(boss: BossReadout) -> float:
	if not boss.active:
		return 0.0
	var by_phase := PHASE_RAGE[clampi(boss.phase, 0, PHASE_RAGE.size() - 1)]
	return maxf(by_phase, boss.enrage_level)


func _place_head(width: float, height: float, depth: float) -> void:
	var size := Vector3(width, height, depth) * HEAD_SIZE
	head.scale = size
	head.position = Vector3(0.0, height + size.y * 0.5, 0.0)
	var front := depth * 0.5
	for k in 2:
		eyes[k].scale = Vector3(width * 0.12, height * 0.06, 0.05)
		eyes[k].position = Vector3(width * (0.18 if k == 0 else -0.18), height * 0.82, front)
	core.scale = Vector3(width, height, 1.0) * CORE_SIZE * (1.0 + 0.25 * _pulse * _rage)
	core.position = Vector3(0.0, height * 0.55, front + 0.01)


## A bullet hit at (x, z): flash the body if it hit the boss rather than something else.
func hit_at(x: float, z: float, w: SimWorld) -> void:
	var boss := w.boss
	if not boss.active:
		return
	if absf(x - boss.x) <= boss.width * 0.5 + 0.3 and absf(z - boss.z) <= boss.depth * 0.5 + 0.6:
		flash(HIT_FLASH_SECONDS, HIT_FLASH_STRENGTH)
		_punch_left = PUNCH_SECONDS


func flash(seconds: float = BIG_FLASH_SECONDS, strength: float = 1.0) -> void:
	if seconds >= _flash_left:
		_flash_left = seconds
		_flash_length = seconds
		_flash_strength = strength


## Advances the flash and the strip's pulse; call once per frame.
func tick(delta: float) -> void:
	_clock += delta
	_flash_left = maxf(_flash_left - delta, 0.0)
	_punch_left = maxf(_punch_left - delta, 0.0)
	var f := _flash_left / _flash_length * _flash_strength if _flash_left > 0.0 else 0.0
	var shade := f + _warn_urgency * 2.0 + _rage * 4.0
	if shade != _shown_flash:
		_shown_flash = shade
		var base := BODY_COLOR.lerp(RAGE_BODY, _rage)
		var winding := base.lerp(WARN_BODY, _warn_urgency)
		_body_material.albedo_color = winding.lerp(FLASH_COLOR, f)
		var eye := EYE_COLOR.lerp(EYE_RAGE_COLOR, _rage)
		_eye_material.albedo_color = eye.lerp(EYE_WARN_COLOR, minf(_warn_urgency * 2.0, 1.0))
	_core_material.albedo_color = CORE_COLOR * (0.6 + 0.6 * _pulse * _rage)


func _render_strip(boss: BossReadout, boss_z: float) -> void:
	var charging := boss.attack_kind == BossAttack.Kind.CHARGE
	strip.visible = boss.state == BossSim.State.TELEGRAPH and charging
	for edge in edges:
		edge.visible = strip.visible
	_pulse = 0.5 + 0.5 * sin(_clock * TAU * lerpf(2.0, 8.0, _warn_urgency))
	if not strip.visible:
		return
	var front := boss_z + boss.depth * 0.5
	var length := maxf(STRIP_REAR_Z - front, 0.1)
	strip.scale = Vector3(boss.strip_width, 1.0, length)
	strip.position = Vector3(boss.target_x, 0.03, front + length * 0.5)
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		edges[k].scale = Vector3(EDGE_WIDTH, 0.02, length)
		var edge_x := boss.target_x + side * boss.strip_width * 0.5
		edges[k].position = Vector3(edge_x, 0.05, front + length * 0.5)
	var a := lerpf(STRIP_ALPHA_MIN, STRIP_ALPHA_MAX, maxf(_warn_urgency, _pulse * 0.6))
	_strip_material.albedo_color = Color(STRIP_COLOR, a)
