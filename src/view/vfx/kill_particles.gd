class_name KillParticles
extends Node3D
## Pooled burst effect for kills (ARCHITECTURE.md 6): every emitter is created in _ready and
## reused round-robin, so combat never instantiates or frees nodes.

const POOL_SIZE := 24
## More kills than this in one frame reuse the same bursts; past a point more debris adds
## nothing a player can see.
const MAX_BURSTS_PER_FRAME := 8

var _pool: Array[CPUParticles3D] = []
var _next: int = 0
var _this_frame: int = 0


func _ready() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, 0.12, 0.12)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.35, 0.25)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	for i in POOL_SIZE:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.amount = 10
		p.lifetime = 0.45
		p.explosiveness = 1.0
		p.mesh = mesh
		p.direction = Vector3.UP
		p.spread = 70.0
		p.initial_velocity_min = 2.5
		p.initial_velocity_max = 5.0
		p.gravity = Vector3(0.0, -14.0, 0.0)
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.2
		add_child(p)
		_pool.append(p)


func _process(_delta: float) -> void:
	_this_frame = 0


func burst(x: float, z: float) -> void:
	if _this_frame >= MAX_BURSTS_PER_FRAME:
		return
	_this_frame += 1
	var p := _pool[_next]
	_next = (_next + 1) % POOL_SIZE
	p.position = Vector3(x, 0.6, z)
	p.restart()
