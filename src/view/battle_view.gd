class_name BattleView
extends Node3D
## Draws a SimWorld (ARCHITECTURE.md 6): one EntityRenderer per entity kind, ground markings
## that scroll with the world, and the pooled kill bursts and sounds driven by sim events.
## Reads the world through its public read-only properties only.

const FLASH_SECONDS := 0.05
const MARK_SPACING := 4.0
const MARK_COUNT := 24
## Gap between a mark's end and the lane edge.
const MARK_MARGIN := 0.2

var _world: SimWorld
var _soldiers: EntityRenderer
var _enemies: EntityRenderer
var _projectiles: EntityRenderer
var _marks: MultiMeshInstance3D
var _particles: KillParticles
var _sfx: SfxPlayer
var _flash := PackedFloat32Array()
var _last_shots: int = 0

@onready var _camera: Camera3D = $Camera3D
@onready var _lane: MeshInstance3D = $Lane


func _ready() -> void:
	_soldiers = _add_renderer(
		_box(0.4, 0.9, 0.4), Color(0.2, 0.55, 0.95), SoldierStore.CAPACITY, 0.45, false
	)
	_enemies = _add_renderer(
		_capsule(0.35, 1.2), Color(0.85, 0.2, 0.2), EnemyStore.CAPACITY, 0.6, false
	)
	_projectiles = _add_renderer(
		_box(0.08, 0.08, 0.45), Color(1.0, 0.85, 0.3), ProjectileStore.CAPACITY, 0.7, true
	)
	_marks = _make_marks()
	add_child(_marks)
	_particles = KillParticles.new()
	add_child(_particles)
	_sfx = SfxPlayer.new()
	add_child(_sfx)
	_flash.resize(EnemyStore.CAPACITY)


func bind(world: SimWorld) -> void:
	_world = world
	_last_shots = world.shots_fired
	(_lane.mesh as PlaneMesh).size.x = world.lane_width
	(_marks.multimesh.mesh as BoxMesh).size.x = world.lane_width - 2.0 * MARK_MARGIN


## alpha: how far the frame is between the previous and the current sim step (0..1).
func render(alpha: float) -> void:
	if _world == null:
		return
	var w := _world
	var n := w.soldier_count
	_soldiers.draw(
		n, w.soldier_x, w.soldier_z, w.soldier_prev_x, w.soldier_prev_z, alpha, PackedFloat32Array()
	)
	n = w.enemy_count
	_update_flash(w, n)
	_enemies.draw(n, w.enemy_x, w.enemy_z, w.enemy_prev_x, w.enemy_prev_z, alpha, _flash)
	n = w.projectile_count
	_projectiles.draw(
		n,
		w.projectile_x,
		w.projectile_z,
		w.projectile_prev_x,
		w.projectile_prev_z,
		alpha,
		PackedFloat32Array()
	)
	var scroll := w.scroll_distance + w.scroll_speed * SimWorld.DT * (alpha - 1.0)
	_marks.position.z = fposmod(scroll, MARK_SPACING)


## Turns the events of this frame into bursts and sounds. The buffer belongs to the caller.
func consume_events(events: SimEventBuffer, delta: float) -> void:
	for i in events.count:
		if events.kind[i] == SimEventBuffer.Kind.ENEMY_KILLED:
			_particles.burst(events.x[i], events.z[i])
			_sfx.enemy_killed()
	if _world != null and _world.shots_fired != _last_shots:
		_last_shots = _world.shots_fired
		_sfx.shots_fired()
	_sfx.flush(delta)


## World units per viewport pixel at the squad's depth, so a drag moves the squad as far on
## screen as the finger moved.
func drag_scale() -> float:
	var width := get_viewport().get_visible_rect().size.x
	if width <= 0.0:
		return 0.0
	var squad := Vector3.ZERO
	var depth := -(_camera.global_transform.affine_inverse() * squad).z
	var screen_y := _camera.unproject_position(squad).y
	var left := _camera.project_position(Vector2(0.0, screen_y), depth)
	var right := _camera.project_position(Vector2(width, screen_y), depth)
	return (right.x - left.x) / width


func _update_flash(w: SimWorld, n: int) -> void:
	var hits := w.enemy_last_hit_step
	var now := w.step_index
	var flash_steps := ceili(FLASH_SECONDS / SimWorld.DT)
	for i in n:
		_flash[i] = 1.0 if now - hits[i] < flash_steps else 0.0


func _add_renderer(
	mesh: Mesh, color: Color, capacity: int, height: float, glow: bool
) -> EntityRenderer:
	var r := EntityRenderer.new()
	r.setup(mesh, color, capacity, height, glow)
	add_child(r)
	return r


func _make_marks() -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = MARK_COUNT
	var mark := BoxMesh.new()
	mark.size = Vector3(1.0, 0.02, 0.25)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.4, 0.44, 0.5)
	mark.material = material
	mm.mesh = mark
	for i in MARK_COUNT:
		mm.set_instance_transform(
			i, Transform3D(Basis(), Vector3(0.0, 0.01, 10.0 - i * MARK_SPACING))
		)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	return node


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(x, y, z)
	return mesh


static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 2
	return mesh
