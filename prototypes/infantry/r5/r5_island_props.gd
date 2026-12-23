extends "res://prototypes/infantry/r5/r5_props.gd"
## The island lane's gates, enemies and boss (P4-A6.0-R5-3): green and red number gates between
## steel posts, and the approved red toy robots with their light baked in. Same calls as the
## game's looks; sizes follow the game (enemy 1.2 m, boss 3.4 m, gate across the whole lane).

const Assets := preload("res://prototypes/infantry/r5/r5_island_assets.gd")
const Shadows := preload("res://prototypes/infantry/r5/r5_shadows.gd")
const Gate := preload("res://prototypes/infantry/r5/r5_island_gate.gd")
const BOT_SHADER := preload("res://prototypes/infantry/r5/shaders/env_bot.gdshader")
## 12 of transform, 4 of colour (white, see env_bot.gdshader), 4 of custom data.
const STRIDE := 20
const CUSTOM_AT := 16
const CAPACITY := 128
## The robot's mesh is 1 m tall.
const ENEMY_SIZE := 1.25
const BOSS_SIZE := 3.4
## A little waddle: steps a second, lean in radians and lift in metres.
const STEP_RATE := 2.2
const WADDLE := 0.11
const HOP := 0.05
## An irrational step gives every enemy its own beat without random numbers.
const PHASE_STEP := 0.6180339887
## Shadows fall to the left and up the lane, away from the sun.
const SHADOW_OFFSET := Vector2(-0.16, -0.08)
## Before an attack the boss glows. The game's turns red, which this one is already, so here he
## pulses between orange and nearly white: beats a second, and the least and most share of it.
const BOSS_GLOW := Color(1.0, 0.5, 0.0)
const BOSS_GLOW_PEAK := Color(1.0, 0.9, 0.5)
const GLOW_RATE := 4.0
const GLOW_LEAST := 0.5
const GLOW_MOST := 0.9

## Set before setup().
var assets: Assets

var _gates: Array[Gate] = []
var _bots: MultiMeshInstance3D
var _buffer := PackedFloat32Array()
var _shadows: Shadows
var _boss_material: ShaderMaterial
var _enemy_x := PackedFloat32Array()
var _enemy_z := PackedFloat32Array()
var _enemy_flash := PackedFloat32Array()
var _boss_at := Vector3.ZERO


func setup(registry: DataRegistry) -> void:
	_shadows = Shadows.new()
	_shadows.name = "Shadows"
	add_child(_shadows)
	_shadows.setup(CAPACITY + 1)
	super(registry)


func advance(delta: float) -> void:
	super(delta)
	_draw_enemies()


func show_gate(
	slot: int, z: float, left: float, right: float, left_kind: int, right_kind: int
) -> void:
	_gates[slot].show_row(z, [left, right], [left_kind, right_kind])


func hide_gate(slot: int) -> void:
	_gates[slot].visible = false


func show_enemies(x: PackedFloat32Array, z: PackedFloat32Array, flash: PackedFloat32Array) -> void:
	enemy_count = mini(x.size(), CAPACITY)
	_enemy_x = x
	_enemy_z = z
	_enemy_flash = flash
	_draw_enemies()


func show_boss(pos: Vector3, pose: BossPose) -> void:
	super(pos, pose)
	_boss_at = Vector3(pos.x, pose.lift, pos.z)
	_draw_shadows()


func hide_boss() -> void:
	super()
	_draw_shadows()


## Whitens the boss for a hit, 0..1.
func flash_boss(amount: float) -> void:
	_boss_material.set_shader_parameter("flash", amount)


func _make_gates() -> void:
	for i in GATE_ROWS:
		var gate := Gate.new()
		add_child(gate)
		gate.setup(assets.meshes["Gate"], _half_lane)
		_gates.append(gate)


func _make_enemies() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = CAPACITY
	mm.visible_instance_count = 0
	mm.mesh = assets.meshes["Bot"]
	_bots = MultiMeshInstance3D.new()
	_bots.name = "Enemies"
	_bots.multimesh = mm
	var material := ShaderMaterial.new()
	material.shader = BOT_SHADER
	material.set_shader_parameter("instanced", true)
	_bots.material_override = material
	_bots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bots.custom_aabb = AABB(Vector3(-20.0, -5.0, -120.0), Vector3(40.0, 20.0, 160.0))
	add_child(_bots)
	_buffer.resize(CAPACITY * STRIDE)
	_buffer.fill(1.0)


func _make_boss() -> void:
	_boss_material = ShaderMaterial.new()
	_boss_material.shader = BOT_SHADER
	var body := MeshInstance3D.new()
	body.mesh = assets.meshes["Boss"]
	body.scale = Vector3.ONE * BOSS_SIZE
	body.material_override = _boss_material
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(body)


func _tint_boss(urgency: float) -> void:
	var beat := 0.5 - 0.5 * cos(_clock * TAU * GLOW_RATE)
	var glow := BOSS_GLOW.lerp(BOSS_GLOW_PEAK, beat)
	glow.a = lerpf(GLOW_LEAST, GLOW_MOST, beat) * minf(urgency * 8.0, 1.0)
	_boss_material.set_shader_parameter("shade", glow)


func _draw_enemies() -> void:
	var has_flash := not _enemy_flash.is_empty()
	for i in enemy_count:
		var beat := (_clock * STEP_RATE + i * PHASE_STEP) * PI
		var lean := WADDLE * sin(beat)
		var c := cos(lean) * ENEMY_SIZE
		var s := sin(lean) * ENEMY_SIZE
		var o := i * STRIDE
		_buffer[o] = c
		_buffer[o + 1] = -s
		_buffer[o + 2] = 0.0
		_buffer[o + 3] = _enemy_x[i]
		_buffer[o + 4] = s
		_buffer[o + 5] = c
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = HOP * absf(sin(beat))
		_buffer[o + 8] = 0.0
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = ENEMY_SIZE
		_buffer[o + 11] = _enemy_z[i]
		_buffer[o + CUSTOM_AT] = _enemy_flash[i] if has_flash else 0.0
	_bots.multimesh.buffer = _buffer
	_bots.multimesh.visible_instance_count = enemy_count
	_draw_shadows()


func _draw_shadows() -> void:
	var size := Vector2(1.25, 0.95) * ENEMY_SIZE
	for i in enemy_count:
		_shadows.put(i, _enemy_x[i], _enemy_z[i], size, SHADOW_OFFSET * ENEMY_SIZE)
	var n := enemy_count
	if _rig.visible:
		# Smaller and further to the side while the boss is in the air, so a jump reads as height.
		var high := clampf(_boss_at.y / BossPose.JUMP_HEIGHT, 0.0, 1.0)
		var wide := lerpf(BossMarks.SHADOW_GROUND, BossMarks.SHADOW_HIGH, high) * BOSS_SIZE
		var side := SHADOW_OFFSET * BOSS_SIZE * (1.0 + high)
		_shadows.put(n, _boss_at.x, _boss_at.z, Vector2(1.12, 0.85) * wide, side)
		n += 1
	_shadows.flush(n)
