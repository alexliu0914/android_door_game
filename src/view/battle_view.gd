class_name BattleView
extends Node3D
## Draws a SimWorld (ARCHITECTURE.md 6): the army (ArmyView), one EntityRenderer each for enemies
## and bullets, the gates, barrels,
## spike traps and boss, ground markings that scroll with the world, and the pooled effects,
## sounds and vibration driven by sim events. Reads the world through its public read-only
## properties only.

const FLASH_SECONDS := 0.05
## How long the whole squad flashes after a gate.
const SQUAD_FLASH_SECONDS := 0.22
const GATE_FLASH_GOOD := Color(1.0, 0.92, 0.6)
const GATE_FLASH_BAD := Color(1.0, 0.25, 0.2)
## Most of it a soldier takes on: the army must stay readable while it grows.
const GATE_FLASH_SHARE := 0.35
const MARK_SPACING := 4.0
const MARK_COUNT := 24
## Gap between a mark's end and the lane edge.
const MARK_MARGIN := 0.2
## The short pause when the boss changes phase (GAME_DESIGN.md 10). Presentation only: the app
## holds the sim clock, so the same inputs still give the same run.
const HITSTOP_SECONDS := 0.1
## Most bullets drawn at once and their opacity (D24): a 300-soldier volley at the top weapon
## tier otherwise filled the lane with one solid colour.
const BULLETS_SHOWN := 220
const BULLET_OPACITY := 0.55
## A barrel blast jolts the camera lightly; the boss's charge is the heavy one.
const EXPLOSION_SHAKE := 0.4
## A soldier gate this big or bigger gets the big golden ring, as does one that at least doubles
## the army.
const BIG_GAIN_SOLDIERS := 20.0
## An enemy is drawn as a capsule this tall.
const ENEMY_HEIGHT := 1.2

## Microseconds the last render() spent on the army.
var army_usec: int = 0

var _world: SimWorld
var _army: ArmyView
var _enemies: EntityRenderer
var _projectiles: EntityRenderer
var _marks: MultiMeshInstance3D
var _gates: GateView
var _crates: CrateView
var _hazards: HazardView
var _boss: BossView
var _boss_fx: BossFeedback
var _numbers: DamageNumbers
var _hitstop_left: float = 0.0
var _vfx: BattleVfx
var _particles: KillParticles
var _sfx: SfxPlayer
var _flash := PackedFloat32Array()
var _squad_flash_color := Color.WHITE
var _squad_flash_left: float = 0.0
var _last_shots: int = 0
## Depth of the formation behind its front row, kept from the last frame for the gate ring.
var _squad_rear: float = 0.0

@onready var _camera: BattleCamera = $Camera3D
@onready var _lane: MeshInstance3D = $Lane


func _ready() -> void:
	_enemies = _add_renderer(
		_capsule(0.35, ENEMY_HEIGHT), Color(0.85, 0.2, 0.2), EnemyStore.CAPACITY, 0.6, false
	)
	# Low, under the enemies' heads and the boss, and thinned and translucent past
	# BULLETS_SHOWN, so a big volley does not hide what it is shooting at (D24).
	_projectiles = _add_renderer(
		_box(0.07, 0.07, 0.45), Color(1.0, 0.85, 0.3), ProjectileStore.CAPACITY, 0.3, true
	)
	_projectiles.set_translucent(BULLET_OPACITY)
	_projectiles.max_visible = BULLETS_SHOWN
	_marks = _make_marks()
	add_child(_marks)
	_gates = GateView.new()
	_gates.name = "Gates"
	add_child(_gates)
	_crates = CrateView.new()
	_crates.name = "Crates"
	add_child(_crates)
	_hazards = HazardView.new()
	_hazards.name = "Hazards"
	add_child(_hazards)
	_boss = BossView.new()
	_boss.name = "Boss"
	add_child(_boss)
	_vfx = BattleVfx.new()
	_vfx.name = "Vfx"
	add_child(_vfx)
	_numbers = DamageNumbers.new()
	_numbers.name = "DamageNumbers"
	add_child(_numbers)
	_particles = KillParticles.new()
	add_child(_particles)
	_sfx = SfxPlayer.new()
	add_child(_sfx)
	_boss_fx = BossFeedback.new()
	_boss_fx.name = "BossFeedback"
	add_child(_boss_fx)
	_boss_fx.setup(_vfx, _sfx, _camera, _boss)
	_flash.resize(EnemyStore.CAPACITY)
	_army = ArmyView.new()
	_army.name = "Army"
	add_child(_army)


## What the drawing needs of the game's data; call once, before the first bind().
func setup(registry: DataRegistry) -> void:
	_army.setup(registry, _vfx)
	_projectiles.gun_line = _army.gun_line
	_camera.configure(CameraFraming.Scene.from_registry(registry))


## The viewport in layout pixels, what the camera hole and the gesture bar take of it, and the
## HUD's height below the camera hole (BattleCamera.set_screen).
func set_screen(size: Vector2, safe_top: float, safe_bottom: float, hud_height: float) -> void:
	_camera.set_screen(size, safe_top, safe_bottom, hud_height)


func bind(world: SimWorld) -> void:
	_world = world
	_last_shots = world.shots_fired
	_squad_flash_left = 0.0
	_hitstop_left = 0.0
	_numbers.clear()
	_army.bind(world)
	_boss_fx.bind(world)
	_camera.reset()
	_gates.remember(world)
	(_lane.mesh as PlaneMesh).size.x = world.lane_width
	(_marks.multimesh.mesh as BoxMesh).size.x = world.lane_width - 2.0 * MARK_MARGIN


## alpha: how far the frame is between the previous and the current sim step (0..1). `events` are
## the frame's, which consume_events() gets right after: the army shows a shot or a blow in the very
## frame it happened.
func render(alpha: float, events: SimEventBuffer = null) -> void:
	if _world == null:
		return
	var w := _world
	if events != null:
		_army.take(w, events)
	var flash := _squad_flash_left / SQUAD_FLASH_SECONDS * GATE_FLASH_SHARE
	_army.set_tint(_squad_flash_color if flash > 0.0 else Color.WHITE, flash)
	var started := Time.get_ticks_usec()
	_army.render(w, alpha, get_process_delta_time())
	army_usec = Time.get_ticks_usec() - started
	var n := w.enemy_count
	_update_flash(w, n)
	_enemies.draw(n, w.enemy_x, w.enemy_z, w.enemy_prev_x, w.enemy_prev_z, alpha, _flash)
	n = w.projectile_count
	_projectiles.drifts = w.projectile_drift
	_projectiles.draw(
		n,
		w.projectile_x,
		w.projectile_z,
		w.projectile_prev_x,
		w.projectile_prev_z,
		alpha,
		PackedFloat32Array(),
		w.projectile_visual_count,
		w.projectile_look
	)
	_gates.render(w, alpha)
	_crates.render(w, alpha)
	_hazards.render(w, alpha)
	_boss.render(w, alpha)
	var scroll := w.scroll_distance + w.scroll_speed * SimWorld.DT * (alpha - 1.0)
	_marks.position.z = fposmod(scroll, MARK_SPACING)


## Turns the events of this frame into effects, sounds and vibration. The buffer belongs to the
## caller.
func consume_events(events: SimEventBuffer, delta: float) -> void:
	for i in events.count:
		# A full volley is 300 of these in a frame; the army has taken them (ArmyView.take).
		if events.kind[i] != SimEventBuffer.Kind.SHOT_FIRED:
			_on_event(events, i)
	if _world != null and _world.shots_fired != _last_shots:
		_last_shots = _world.shots_fired
		_sfx.shots_fired()
	_squad_flash_left = maxf(_squad_flash_left - delta, 0.0)
	_gates.tick(delta)
	_boss.tick(delta)
	_boss_fx.tick(delta)
	_numbers.flush(delta)
	_hitstop_left = maxf(_hitstop_left - delta, 0.0) + _boss_fx.take_hitstop()
	_vfx.update(delta)
	if _world != null:
		_gates.remember(_world)
		_follow_camera(delta)
	_sfx.flush(delta)


## Settings switch for floating damage numbers (GAME_DESIGN.md 10).
func set_damage_numbers(on: bool) -> void:
	_numbers.enabled = on


## Settings switch for picture quality (P4-A6.1): the soldiers' level of detail and anti-aliasing.
func set_quality(high: bool) -> void:
	_army.set_model(load(SoldierModel.STANDARD if high else SoldierModel.LITE) as SoldierModel)
	get_viewport().msaa_3d = Viewport.MSAA_2X if high else Viewport.MSAA_DISABLED


func damage_numbers_enabled() -> bool:
	return _numbers.enabled


## True during the short pause of a boss phase change; the app does not advance the sim then.
func in_hitstop() -> bool:
	return _hitstop_left > 0.0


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


func _on_event(events: SimEventBuffer, i: int) -> void:
	var x := events.x[i]
	var z := events.z[i]
	match events.kind[i]:
		SimEventBuffer.Kind.ENEMY_KILLED:
			_particles.burst(x, z)
			_sfx.enemy_killed()
		SimEventBuffer.Kind.ENEMY_HIT:
			_vfx.hit(x, z)
			_numbers.add_hit(x, z, events.value[i])
		SimEventBuffer.Kind.GATE_PASSED:
			_gate_passed(x, z, events.value[i], events.ival[i])
		SimEventBuffer.Kind.GATE_GREW:
			_gates.pop_gate_at(x, z)
			_sfx.gate_grew()
		SimEventBuffer.Kind.SOLDIERS_ADDED:
			# The boss fight's reserve comes one by one, many a second: a ring for each would lie
			# over the army as one white disc. Its streaks show it (BossFeedback).
			if _world == null or not _world.boss.active or events.value[i] > 1.0:
				_vfx.soldiers_added(x)
			_sfx.soldiers_landed()
		SimEventBuffer.Kind.SOLDIER_LANDED:
			# Before its first step a newcomer at the wall still has a place beyond it.
			var half := (_lane.mesh as PlaneMesh).size.x * 0.5
			_vfx.soldier_landed(clampf(x, -half, half), z)
			_boss_fx.arrived(x, z)
		_:
			_on_object_event(events.kind[i], x, z, events.value[i], events.ival[i])


## Events of the P3 lane objects and the boss.
func _on_object_event(kind: int, x: float, z: float, value: float, ival: int) -> void:
	match kind:
		SimEventBuffer.Kind.OBJECT_HIT:
			_vfx.hit(x, z)
			_numbers.add_hit(x, z, value)
			_boss.hit_at(x, z, _world)
		SimEventBuffer.Kind.SEAL_BROKEN:
			_vfx.seal_shatter(_gates.span_of_passed(x, ival), z)
			_gates.pop_gate_at(x, z)
			_sfx.play(SfxPlayer.OneShot.SEAL)
			Haptics.vibrate(Haptics.BREAK)
		SimEventBuffer.Kind.GATE_SEALED_PASSED:
			_vfx.dud(_gates.span_of_passed(x, ival), z)
			_sfx.play(SfxPlayer.OneShot.DULL)
		SimEventBuffer.Kind.CRATE_BROKEN:
			_vfx.crate_burst(x, z, CrateSlot.COLORS.get(ival, Color.WHITE))
			_sfx.play(SfxPlayer.OneShot.CRATE)
			Haptics.vibrate(Haptics.BREAK)
		SimEventBuffer.Kind.RUN_ENDED:
			if ival == SimWorld.Phase.WON:
				_vfx.boss_burst(x, z, _world.boss.width if _world != null else 2.0)
				_hitstop_left = HITSTOP_SECONDS
				_camera.shake(1.6)
				_sfx.play(SfxPlayer.OneShot.VICTORY)
				Haptics.vibrate(Haptics.BOSS_DEFEATED)
		_:
			if not _boss_fx.on_event(kind, x, z, value, ival):
				_on_hazard_event(kind, x, z, value)


## Events of the D23 lane hazards: explosive barrels and spike traps.
func _on_hazard_event(kind: int, x: float, z: float, value: float) -> void:
	match kind:
		SimEventBuffer.Kind.EXPLOSION:
			_vfx.explosion(x, z, value)
			_sfx.play(SfxPlayer.OneShot.EXPLOSION)
			_camera.shake(EXPLOSION_SHAKE)
			Haptics.vibrate(Haptics.BREAK)
		SimEventBuffer.Kind.SPIKE_HIT:
			_vfx.spike_hit(x, z)
			_sfx.play(SfxPlayer.OneShot.SPIKE)


func _gate_passed(x: float, z: float, value: float, kind: int) -> void:
	var positive := GateText.is_positive(kind, value)
	_vfx.gate_shatter(_gates.span_of_passed(x, kind), z, positive)
	_squad_flash_color = GATE_FLASH_GOOD if positive else GATE_FLASH_BAD
	_squad_flash_left = SQUAD_FLASH_SECONDS
	_sfx.gate_passed(positive, kind == GateEffect.Kind.MULTIPLY)
	Haptics.vibrate(Haptics.gate_pattern(kind, value))
	if is_gain(kind, value) and _world != null:
		var big := is_big_gain(kind, value, _world.soldier_count)
		_vfx.gold_ring(_world.squad_x, _squad_rear * 0.5, big)


## Whether a passed gate gave something (P3-18): a "+0" or "×1" is no reward.
static func is_gain(kind: int, value: float) -> bool:
	if kind == GateEffect.Kind.MULTIPLY:
		return value > 1.0
	return value > 0.0


## A multiplier, or soldiers that at least double the army or number BIG_GAIN_SOLDIERS.
## soldiers_after is the army once the gate applied.
static func is_big_gain(kind: int, value: float, soldiers_after: int) -> bool:
	match kind:
		GateEffect.Kind.MULTIPLY:
			return value > 1.0
		GateEffect.Kind.COUNT, GateEffect.Kind.UNIT:
			return value >= minf(BIG_GAIN_SOLDIERS, maxf(soldiers_after - value, 1.0))
	return false


## Keeps the whole drawn army on screen; the camera eases back as it grows.
func _follow_camera(delta: float) -> void:
	var extent := _army.extent()
	_squad_rear = extent.y
	_camera.follow(_world.soldier_count, extent, delta)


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
