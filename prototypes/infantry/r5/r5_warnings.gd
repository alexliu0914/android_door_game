extends Node3D
## The boss's ground warnings and strike flashes for both environments (P4-A6.0-R5-3). The jump's
## circle is the game's BossMarks; it and BossPose read a BossReadout, so a bare SimState is filled
## by hand here, with no sim running. The charge strip repeats view/boss/boss_view.gd with its
## constants, because BossView itself needs a world. The landing's ring is the game's BattleVfx.

enum Act { IDLE, WALK, CHARGE_WARN, CHARGE, JUMP_WARN, JUMP, RECOVER }

const FLASH_SECONDS := 0.14
const FLASH_COLOR := Color(1.0, 0.72, 0.42)
const FLASH_ALPHA := 0.8

var strip: MeshInstance3D
var edges: Array[MeshInstance3D] = []
var marks: BossMarks
var vfx: BattleVfx
var clock: float = 0.0
## The islands draw a softer shadow under the boss themselves.
var boss_shadow: bool = true

var _state: SimState
var _boss: BossReadout
var _def: BossDef
var _strip_material: StandardMaterial3D
var _boss_at := Vector3.ZERO
var _lift: float = 0.0
var _charge := Vector3(0.0, 0.0, -1.0)
var _circle_progress: float = -1.0
var _flash_box: MeshInstance3D
var _flash_disc: MeshInstance3D
var _flash_material: StandardMaterial3D
var _flash_left: float = 0.0


func setup(registry: DataRegistry) -> void:
	var config := RunConfig.new(1, RunConfig.Mode.BATTLE, 0, registry.levels[0].id)
	_state = SimState.new(config, registry)
	_boss = BossReadout.new(_state)
	_def = _state.boss_def()
	marks = BossMarks.new()
	add_child(marks)
	vfx = BattleVfx.new()
	add_child(vfx)
	_make_strip()
	_make_flash()
	_draw()


func set_boss(pos: Vector3) -> void:
	_boss_at = pos
	_state.boss_active = true


## The game's pose for one act; see BossPose.of. `progress` is 0..1 through the act.
func boss_pose(act: int, progress: float, side: float) -> BossPose:
	var s := _state
	var t := clampf(progress, 0.0, 1.0)
	var keep := [s.boss_active, s.boss_state, s.boss_attack_kind, s.boss_timer, s.boss_warn_total]
	s.boss_active = true
	s.boss_attack_phase = 0
	s.boss_vx = side
	s.boss_state = _state_of(act)
	var jumping := act == Act.JUMP_WARN or act == Act.JUMP
	s.boss_attack_kind = BossAttack.Kind.JUMP if jumping else BossAttack.Kind.CHARGE
	s.boss_warn_total = 1.0
	s.boss_timer = 1.0 - t
	if act == Act.RECOVER:
		s.boss_timer = BossPose.RECOVER_SECONDS * (1.0 - t)
	s.boss_jump_t = _def.jump_airtime[0] * t if _def.has_jump else 0.0
	var speed := BossPose.WALK_PACE if act == Act.WALK else 0.0
	var pose := BossPose.of(_boss, speed, clock)
	_lift = pose.lift
	s.boss_active = keep[0]
	s.boss_state = keep[1]
	s.boss_attack_kind = keep[2]
	s.boss_timer = keep[3]
	s.boss_warn_total = keep[4]
	return pose


func warn_charge(x: float, width: float, progress: float) -> void:
	_charge = Vector3(x, width, progress)
	_draw_strip()


func warn_circle(x: float, z: float, radius: float, progress: float) -> void:
	_circle_progress = progress
	_state.boss_target_x = x
	_state.boss_target_z = z
	_state.boss_strip = radius
	_draw_circle()


func strike_charge(x: float, width: float) -> void:
	warn_charge(x, width, -1.0)
	var front := _boss_at.z + _def.depth * 0.5
	var length := maxf(BossView.STRIP_REAR_Z - front, 0.1)
	_flash_box.scale = Vector3(width, 1.0, length)
	_flash_box.position = Vector3(x, 0.07, front + length * 0.5)
	_start_flash(_flash_box)


func strike_circle(x: float, z: float, radius: float) -> void:
	warn_circle(x, z, radius, -1.0)
	_flash_disc.scale = Vector3(radius, 1.0, radius)
	_flash_disc.position = Vector3(x, 0.07, z)
	vfx.shockwave(x, z, radius)
	_start_flash(_flash_disc)


func advance(delta: float) -> void:
	clock += delta
	vfx.update(delta)
	# An idle pool would still cost its draw call.
	for pool: PopPool in vfx.get_children():
		pool.visible = pool.live_count() > 0
	_flash_left = maxf(_flash_left - delta, 0.0)
	var glow := _flash_left / FLASH_SECONDS
	_flash_material.albedo_color = Color(FLASH_COLOR, FLASH_ALPHA * glow)
	if _flash_left <= 0.0:
		_flash_box.visible = false
		_flash_disc.visible = false
	_draw()


func clear() -> void:
	_state.boss_active = false
	_charge.z = -1.0
	_circle_progress = -1.0
	_flash_left = 0.0
	_flash_box.visible = false
	_flash_disc.visible = false
	vfx.update(1000.0)
	_draw()


func _draw() -> void:
	_draw_strip()
	_draw_circle()


## BossView's beat: faster as the warning runs out.
func _pulse(urgency: float) -> float:
	return 0.5 + 0.5 * sin(clock * TAU * lerpf(2.0, 8.0, urgency))


func _draw_strip() -> void:
	var on := _charge.z >= 0.0
	strip.visible = on
	for edge in edges:
		edge.visible = on
	if not on:
		return
	var urgency := clampf(_charge.z, 0.0, 1.0)
	var front := _boss_at.z + _def.depth * 0.5
	var length := maxf(BossView.STRIP_REAR_Z - front, 0.1)
	strip.scale = Vector3(_charge.y, 1.0, length)
	strip.position = Vector3(_charge.x, 0.03, front + length * 0.5)
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		edges[k].scale = Vector3(BossView.EDGE_WIDTH, 0.02, length)
		var edge_x := _charge.x + side * _charge.y * 0.5
		edges[k].position = Vector3(edge_x, 0.05, front + length * 0.5)
	var strongest := maxf(urgency, _pulse(urgency) * 0.6)
	var a := lerpf(BossView.STRIP_ALPHA_MIN, BossView.STRIP_ALPHA_MAX, strongest)
	_strip_material.albedo_color = Color(BossView.STRIP_COLOR, a)


func _draw_circle() -> void:
	var s := _state
	var active := s.boss_active
	var on := _circle_progress >= 0.0
	# The marks are drawn for a boss on the field; a circle shown without one still needs them.
	s.boss_active = active or on
	s.boss_attack_kind = BossAttack.Kind.JUMP if on else BossAttack.Kind.CHARGE
	s.boss_state = BossSim.State.REST
	if on:
		s.boss_state = _state_of(Act.JUMP_WARN if _circle_progress < 1.0 else Act.JUMP)
	var urgency := clampf(_circle_progress, 0.0, 1.0)
	marks.render(_boss, _boss_at.x, _boss_at.z, _lift, urgency, _pulse(urgency))
	marks.shadow.visible = active and boss_shadow
	s.boss_active = active


static func _state_of(act: int) -> int:
	match act:
		Act.CHARGE_WARN, Act.JUMP_WARN:
			return BossSim.State.TELEGRAPH
		Act.CHARGE:
			return BossSim.State.CHARGE
		Act.JUMP:
			return BossSim.State.JUMP
		Act.RECOVER:
			return BossSim.State.RECOVER
	return BossSim.State.REST


func _make_strip() -> void:
	_strip_material = BossMarks.flat(BossView.STRIP_COLOR)
	strip = _ground(PlaneMesh.new(), _strip_material)
	(strip.mesh as PlaneMesh).size = Vector2.ONE
	var edge_material := BossMarks.flat(BossView.EDGE_COLOR)
	for k in 2:
		edges.append(_ground(BoxMesh.new(), edge_material))


func _make_flash() -> void:
	_flash_material = BossMarks.flat(FLASH_COLOR)
	_flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_box = _ground(PlaneMesh.new(), _flash_material)
	(_flash_box.mesh as PlaneMesh).size = Vector2.ONE
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.01
	disc.radial_segments = 40
	disc.rings = 1
	_flash_disc = _ground(disc, _flash_material)


func _start_flash(node: MeshInstance3D) -> void:
	_flash_box.visible = node == _flash_box
	_flash_disc.visible = node == _flash_disc
	_flash_left = FLASH_SECONDS
	_flash_material.albedo_color = Color(FLASH_COLOR, FLASH_ALPHA)


func _ground(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	add_child(node)
	return node
