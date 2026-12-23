extends Node3D
## Gates, enemies and the boss as the game draws them, without a SimWorld (P4-A6.0-R5-3): the gate
## is the game's own GateSlot, the enemies its EntityRenderer with its red capsules, the boss is
## put together from BossView's numbers and posed by the game's BossPose. r5_island_props.gd swaps
## the looks and keeps the calls. Positions always come from the caller.

const GATE_ROWS := 2
const GATE_MARGIN := 0.0
const ENEMY_COLOR := Color(0.85, 0.2, 0.2)
const ENEMY_RADIUS := 0.35
const ENEMY_HEIGHT := 1.2

var enemy_count: int = 0

var _registry: DataRegistry
var _half_lane: float = 4.5
var _slots: Array[GateSlot] = []
var _enemies: EntityRenderer
var _boss_def: BossDef
var _rig: Node3D
var _boss_label: Label3D
var _body_material: StandardMaterial3D
var _eye_material: StandardMaterial3D
var _clock: float = 0.0


func setup(registry: DataRegistry) -> void:
	_registry = registry
	_half_lane = registry.battle.lane_width * 0.5
	_boss_def = registry.bosses[0]
	_make_gates()
	_make_enemies()
	_rig = Node3D.new()
	_rig.name = "Boss"
	_rig.visible = false
	add_child(_rig)
	_make_boss()


func advance(delta: float) -> void:
	_clock += delta


func show_gate(
	slot: int, z: float, left: float, right: float, left_kind: int, right_kind: int
) -> void:
	var values: Array[float] = [left, right]
	var kinds: Array[int] = [left_kind, right_kind]
	for side in 2:
		var span := Vector2(-_half_lane, 0.0) if side == 0 else Vector2(0.0, _half_lane)
		_slots[slot * 2 + side].show_gate(0, kinds[side], values[side], false, span, z, 0.0)


func hide_gate(slot: int) -> void:
	for side in 2:
		_slots[slot * 2 + side].visible = false


func show_enemies(x: PackedFloat32Array, z: PackedFloat32Array, flash: PackedFloat32Array) -> void:
	enemy_count = mini(x.size(), EnemyStore.CAPACITY)
	_enemies.draw(enemy_count, x, z, x, z, 1.0, flash)


func show_boss(pos: Vector3, pose: BossPose) -> void:
	_rig.visible = true
	_rig.position = Vector3(pos.x, pose.lift, pos.z)
	_rig.rotation = Vector3(pose.pitch, 0.0, pose.roll)
	_rig.scale = Vector3(1.0 + pose.squash * 0.5, 1.0 - pose.squash, 1.0 + pose.squash * 0.5)
	_tint_boss(pose.urgency)
	if _boss_label != null:
		var top := BossView.HEIGHT * (1.0 - pose.squash) * (1.0 + BossView.HEAD_SIZE.y)
		_boss_label.visible = true
		_boss_label.position = Vector3(pos.x, pose.lift + top + 0.6, pos.z)


func hide_boss() -> void:
	_rig.visible = false
	if _boss_label != null:
		_boss_label.visible = false


func clear() -> void:
	for slot in GATE_ROWS:
		hide_gate(slot)
	show_enemies(PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array())
	hide_boss()


# --- the game's looks ---------------------------------------------------------------------------


func _make_gates() -> void:
	for i in GATE_ROWS * 2:
		var gate := GateSlot.new()
		add_child(gate)
		_slots.append(gate)


## As view/battle_view.gd sets them up.
func _make_enemies() -> void:
	var capsule := CapsuleMesh.new()
	capsule.radius = ENEMY_RADIUS
	capsule.height = ENEMY_HEIGHT
	capsule.radial_segments = 8
	capsule.rings = 2
	_enemies = EntityRenderer.new()
	_enemies.name = "Enemies"
	_enemies.setup(capsule, ENEMY_COLOR, EnemyStore.CAPACITY, ENEMY_HEIGHT * 0.5, false)
	add_child(_enemies)


## BossView's body, head and eyes, in its sizes; it cannot be used itself because it reads a world.
func _make_boss() -> void:
	_body_material = StandardMaterial3D.new()
	_body_material.albedo_color = BossView.BODY_COLOR
	_eye_material = StandardMaterial3D.new()
	_eye_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_eye_material.albedo_color = BossView.EYE_COLOR
	var size := Vector3(_boss_def.width * BossView.DRAW_WIDEN, BossView.HEIGHT, _boss_def.depth)
	_box(size, Vector3(0.0, size.y * 0.5, 0.0), _body_material)
	var head := size * BossView.HEAD_SIZE
	_box(head, Vector3(0.0, size.y + head.y * 0.5, 0.0), _body_material)
	for side: float in [-1.0, 1.0]:
		var at := Vector3(size.x * 0.18 * side, size.y * 0.82, size.z * 0.5)
		_box(Vector3(size.x * 0.12, size.y * 0.06, 0.05), at, _eye_material)
	_boss_label = Label3D.new()
	_boss_label.text = _boss_def.label
	_boss_label.font_size = 96
	_boss_label.outline_size = 16
	_boss_label.pixel_size = 0.008
	_boss_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_boss_label.shaded = false
	_boss_label.no_depth_test = true
	_boss_label.visible = false
	add_child(_boss_label)


func _tint_boss(urgency: float) -> void:
	_body_material.albedo_color = BossView.BODY_COLOR.lerp(BossView.WARN_BODY, urgency)
	_eye_material.albedo_color = BossView.EYE_COLOR.lerp(
		BossView.EYE_WARN_COLOR, minf(urgency * 2.0, 1.0)
	)


func _box(size: Vector3, at: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.material_override = material
	_rig.add_child(node)
