class_name BossFeedback
extends Node3D
## Effects, sounds and vibration of the boss's events (P4-A, P4-A2; ARCHITECTURE.md 6, 4.15),
## moved out of BattleView. Presentation only: it reads events and the world's readouts.
##
## A landing attack (P4-A2): the soldiers it knocked out fly back and fade where they stood (a few
## shards each, capped) and the real loss floats over the area ("-32"). The gap stays open: the
## reserve arrives later (BossRefill, P4-A5), and each soldier it sends, the emergency
## reinforcement's too, grows in from small and dark over REFILL_SECONDS with a short streak from
## the back of the army. They already stand, collide and shoot where they are drawn; only their
## size and shade change. Nothing flashes the whole army.

## How long a refilled soldier takes to look whole again (0.35-0.65 s asked).
const REFILL_SECONDS := 0.5
const REFILL_SCALE := 0.45
const REFILL_DIM := 0.85
## What the soldiers' flash shades towards while they refill: a dark blue, not white.
const DIM_COLOR := Color(0.08, 0.1, 0.18)
## Per frame: soldiers that get knock-back shards, and refills that get a streak.
const KNOCKS_PER_FRAME := 40
const STREAKS_PER_FRAME := 24
const LOSS_LABELS := 3
const LOSS_LIFE := 1.0
const LOSS_COLOR := Color(1.0, 0.3, 0.25)
## A jump's landing: a light jolt, lighter than a charge that hits (P4-A); the smash in between.
const LANDING_SHAKE := 0.55
const SMASH_SHAKE := 0.7
## The short pause of a phase change (GAME_DESIGN.md 10). Two changes close together pause once.
const HITSTOP_SECONDS := 0.1
const PAUSE_GAP := 2.0

var _world: SimWorld
var _vfx: BattleVfx
var _sfx: SfxPlayer
var _camera: BattleCamera
var _boss: BossView
var _soldiers: EntityRenderer
## Seconds left of each refill's growing back, by its SoldierStore.ident: an index would go
## stale as soon as a later removal swaps the soldier elsewhere.
var _refill_left := {}
## Ident and place of each refill this frame.
var _pending := PackedVector3Array()
var _knocks: int = 0
var _streaks: int = 0
var _hitstop: float = 0.0
var _since_pause: float = PAUSE_GAP
var _loss_labels: Array[Label3D] = []
var _loss_age := PackedFloat32Array()
var _loss_next: int = 0


func setup(
	vfx: BattleVfx, sfx: SfxPlayer, camera: BattleCamera, boss: BossView, soldiers: EntityRenderer
) -> void:
	_vfx = vfx
	_sfx = sfx
	_camera = camera
	_boss = boss
	_soldiers = soldiers
	for k in LOSS_LABELS:
		var label := Label3D.new()
		label.font_size = 96
		label.outline_size = 18
		label.pixel_size = 0.011
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.shaded = false
		label.no_depth_test = true
		label.modulate = LOSS_COLOR
		label.visible = false
		add_child(label)
		_loss_labels.append(label)
		_loss_age.append(LOSS_LIFE)


func bind(world: SimWorld) -> void:
	_world = world
	_refill_left.clear()
	_pending.clear()
	_hitstop = 0.0
	_since_pause = PAUSE_GAP
	for k in LOSS_LABELS:
		_loss_age[k] = LOSS_LIFE
		_loss_labels[k].visible = false


## Handles one event if it is the boss's; false when it is not.
func on_event(kind: int, x: float, z: float, value: float, ival: int) -> bool:
	var k := SimEventBuffer.Kind
	match kind:
		k.BOSS_TELEGRAPH, k.BOSS_JUMP_TELEGRAPH, k.BOSS_SMASH_TELEGRAPH:
			_sfx.play(SfxPlayer.OneShot.WARNING)
		k.BOSS_JUMP_LANDED:
			_vfx.shockwave(x, z, _world.boss.jump_radius)
			_landed(x, z, value, LANDING_SHAKE, Haptics.CHARGE_HIT)
		k.BOSS_CHARGE_HIT:
			_landed(x, 1.0, value, 0.8 if value > 0.0 else 0.3, Haptics.CHARGE_HIT)
		k.BOSS_SMASH_LANDED:
			var boss := _world.boss
			_vfx.slam(x, z, boss.smash_width, boss.smash_depth)
			_landed(x, z + boss.smash_depth * 0.5, value, SMASH_SHAKE, Haptics.SMASH_HIT)
		k.BOSS_PHASE_CHANGED:
			_phase_changed()
		k.BOSS_ENRAGED:
			_sfx.play(SfxPlayer.OneShot.RAGE)
			if ival == BossSim.Alert.FULL:
				_camera.shake(0.8)
				Haptics.vibrate(Haptics.BOSS_PHASE)
		k.BOSS_DODGED:
			_sfx.play(SfxPlayer.OneShot.DODGE)
		k.BOSS_RESCUE:
			Haptics.vibrate(Haptics.RESCUE)
		k.SOLDIER_KILLED:
			_soldier_killed(x, z)
		_:
			return false
	return true


func _landed(x: float, z: float, knocked: float, shake: float, buzz: Vector2) -> void:
	_sfx.play(SfxPlayer.OneShot.BOOM)
	_camera.shake(shake)
	Haptics.vibrate(buzz if knocked > 0.0 else Haptics.BREAK)
	if knocked > 0.0:
		_show_loss(x, z, int(knocked))


func _phase_changed() -> void:
	_boss.flash()
	_sfx.play(SfxPlayer.OneShot.RAGE)
	Haptics.vibrate(Haptics.BOSS_PHASE)
	if _since_pause >= PAUSE_GAP:
		_since_pause = 0.0
		_hitstop = HITSTOP_SECONDS
		_camera.shake(1.0)


## A soldier fell while the boss is on the field: shards fly back where it stood.
func _soldier_killed(x: float, z: float) -> void:
	if _world == null or not _world.boss.active:
		return
	if _knocks < KNOCKS_PER_FRAME:
		_knocks += 1
		_vfx.knocked(x, z)


## A soldier (its SoldierStore.ident) took its place on the field at (x, z). In the boss fight it
## is the reserve arriving (BossRefill, P4-A5): it grows in.
func arrived(x: float, z: float, ident: int) -> void:
	if _world != null and _world.boss.active and ident > 0:
		_pending.append(Vector3(ident, x, z))


## The pause of a phase change, taken once.
func take_hitstop() -> float:
	var h := _hitstop
	_hitstop = 0.0
	return h


## Called once per frame after the events: starts the refills' growing back, ages the effects.
func tick(delta: float) -> void:
	_since_pause += delta
	if not _pending.is_empty() and _world != null:
		_start_refills()
	_pending.clear()
	_knocks = 0
	_streaks = 0
	for id: int in _refill_left.keys():
		var left: float = _refill_left[id] - delta
		if left > 0.0:
			_refill_left[id] = left
		else:
			_refill_left.erase(id)
	for k in LOSS_LABELS:
		if _loss_age[k] >= LOSS_LIFE:
			continue
		_loss_age[k] += delta
		var t := minf(_loss_age[k] / LOSS_LIFE, 1.0)
		var label := _loss_labels[k]
		label.visible = t < 1.0
		label.position.y = 2.2 + 1.2 * t
		label.modulate.a = 1.0 - t * t
		label.outline_modulate.a = 1.0 - t * t


func _start_refills() -> void:
	var rear := 0.0
	for z in _world.soldier_z:
		rear = maxf(rear, z)
	for p in _pending:
		_refill_left[int(p.x)] = REFILL_SECONDS
		if _streaks < STREAKS_PER_FRAME:
			_streaks += 1
			_vfx.refill_streak(Vector3(p.y, 0.5, rear + 1.0), Vector3(p.y, 0.5, p.z))


## Writes the refills' shrink and shade into the soldiers' per-instance arrays; `idents` is each
## drawn soldier's ident (SimWorld.soldier_ident).
func apply(flash: PackedFloat32Array, scales: PackedFloat32Array, idents: PackedInt32Array) -> void:
	if _refill_left.is_empty():
		for i in idents.size():
			scales[i] = 1.0
		return
	for i in idents.size():
		var t: float = _refill_left.get(idents[i], 0.0) / REFILL_SECONDS
		scales[i] = lerpf(1.0, REFILL_SCALE, t)
		if t > 0.0:
			flash[i] = maxf(flash[i], REFILL_DIM * t)
	_soldiers.set_flash_color(DIM_COLOR)


## Refills still growing back (tests and the debug overlay).
func refilling_count() -> int:
	return _refill_left.size()


func _show_loss(x: float, z: float, lost: int) -> void:
	var k := _loss_next
	_loss_next = (_loss_next + 1) % LOSS_LABELS
	var label := _loss_labels[k]
	label.text = "-%d" % lost
	label.position = Vector3(x, 2.2, z)
	label.visible = true
	_loss_age[k] = 0.0
