class_name ArmyView
extends Node3D
## The player's army on screen (P4-A6.1, ARCHITECTURE.md 6.1): ArmyMapper says which figures stand
## where, this node says what they do (clip, step phase, recoil, hits, facing, muzzle flashes) and
## SoldierRenderer and SoldierShadows draw them, two draw calls in all. Its clock is the run's own:
## when the sim stands still (hit stop, a slowed or paused game) every animation does too, and goes
## on from the same frame. Reads the world only.

## Playback of the running clips (D34); their feet fit a road moving at 2.2 m/s.
const STEP_RATE := 1.4
## How much one soldier's pace may differ from the average, so the army drifts out of step.
const PACE_SPREAD := 0.05
## Irrational steps give every id its own well spread phase and pace without random numbers.
const PHASE_STEP := 0.6180339887
const PACE_STEP := 0.7548776662
## Seconds without a shot after which the army lowers its guns.
const AIM_SECONDS := 0.6
## In the boss fight the road stands still; from this many metres a second sideways the army runs,
## and at least so long, so that small corrections of the thumb do not make the legs twitch.
const SIDESTEP_SPEED := 0.8
const SIDESTEP_SECONDS := 0.25
## How far a shot throws a soldier back, in metres. Every man of a small squad shows it in full; in
## a crowd that fires at random as much would shimmer, so there it is less.
const RECOIL := 0.06
const RECOIL_IN_CROWD := 0.03
const SQUAD_FIGURES := 40.0
const CROWD_FIGURES := 150.0
## A figure smaller than this has not really arrived and fires no visible shot.
const SHOOTS_FROM := 0.4
## The flash of a hit is gone before the clip leans furthest back.
const HIT_FLASH := 0.5
const HIT_FLASH_SECONDS := 0.07
## Longest frame that is played in full; a longer one slows the figures down instead.
const LONGEST_FRAME := 0.1
## The flash of a gun with several pellets is this much larger.
const FAN_FLASH := 1.5

var mapper: ArmyMapper
var gun_line: GunLine
var renderer: SoldierRenderer
var shadows: SoldierShadows

var _rules: ArmyRules
var _vfx: BattleVfx
var _fans := PackedByteArray()
var _aim := SquadAim.new()
var _cue := ArmyMapper.Cue.new()
var _clock: float = 0.0
var _stride: float = 0.0
var _since_shot: float = INF
var _sidestep_left: float = 0.0
var _phase := PackedFloat32Array()
var _flash := PackedFloat32Array()
## The frame's shots as the sim fired them: x, z and unit type.
var _shots := PackedVector3Array()
var _tint: float = 0.0


func setup(registry: DataRegistry, vfx: BattleVfx) -> void:
	_vfx = vfx
	_rules = ArmyRules.new(registry)
	for unit in registry.units:
		_fans.append(int(unit.shots > 1))
	mapper = ArmyMapper.new(_rules)
	gun_line = GunLine.new(_rules.half_lane)
	shadows = SoldierShadows.new()
	shadows.name = "Shadows"
	add_child(shadows)
	shadows.setup(ArmyFrame.CAPACITY)
	renderer = SoldierRenderer.new()
	renderer.name = "Soldiers"
	add_child(renderer)
	renderer.setup(load(SoldierModel.STANDARD) as SoldierModel, ArmyFrame.CAPACITY)
	_phase.resize(ArmyFrame.CAPACITY)
	_flash.resize(ArmyFrame.CAPACITY)


func bind(world: SimWorld) -> void:
	mapper.bind(world)
	_aim.reset()
	_forget_events()
	_clock = _time_of(world, 1.0)
	_stride = 0.0
	_since_shot = INF
	_sidestep_left = 0.0
	_tint = 0.0
	renderer.play(SoldierModel.Clip.RUN, SoldierModel.Clip.RUN, true)


func set_model(model: SoldierModel) -> void:
	renderer.set_model(model)


## Colours everybody by `share` for this frame (a gate's effect); the hit flashes use the same
## colour while it lasts.
func set_tint(color: Color, share: float) -> void:
	_tint = share
	renderer.set_flash_color(color)


## Takes what the army needs from the frame's events; call before render().
func take(world: SimWorld, events: SimEventBuffer) -> void:
	for i in events.count:
		match events.kind[i]:
			SimEventBuffer.Kind.SHOT_FIRED:
				_shots.append(Vector3(events.x[i], events.z[i], events.ival[i]))
			SimEventBuffer.Kind.BOSS_JUMP_LANDED, SimEventBuffer.Kind.BOSS_CHARGE_HIT:
				_cue.blow = ArmyBlow.landed(world.boss)
			SimEventBuffer.Kind.BOSS_SMASH_LANDED:
				_cue.blow = ArmyBlow.landed(world.boss)
			SimEventBuffer.Kind.BOSS_RESCUE:
				_cue.rescue = true


## `alpha` as in BattleView.render(); `frame_seconds` is the real time since the last frame, used
## only once the run is over.
func render(world: SimWorld, alpha: float, frame_seconds: float) -> void:
	var delta := _run_seconds(world, alpha, frame_seconds)
	var before := mapper.frame.squad_x
	# A finished run stands still, the road too, while the last ones still fall.
	var ground := 0.0 if _is_over(world) else world.scroll_speed * delta
	mapper.update(world, alpha, delta, ground, _cue)
	var frame := mapper.frame
	var slid := frame.squad_x - before
	_vfx.carry_muzzles(slid)
	_choose_clip(world, delta, absf(slid))
	_turn_figures(world, delta)
	_animate()
	_fire(world)
	gun_line.follow(frame, renderer.muzzle(0.0, 0.0))
	var crowd := smoothstep(SQUAD_FIGURES, CROWD_FIGURES, float(frame.standing))
	renderer.recoil = lerpf(RECOIL, RECOIL_IN_CROWD, crowd)
	renderer.draw(frame, _phase, _flash)
	if shadows.visible:
		shadows.draw(frame)
	_forget_events()


## The step phase of instance i as last drawn (tests).
func phase_of(i: int) -> float:
	return _phase[i]


## Furthest figure from the lane's middle and rearmost figure, for the camera.
func extent() -> Vector2:
	var frame := mapper.frame
	var out := Vector2.ZERO
	for i in frame.standing:
		out = out.max(Vector2(absf(frame.x[i]), frame.z[i]))
	return out


func _forget_events() -> void:
	_shots.clear()
	_cue.blow = null
	_cue.rescue = false


func _time_of(world: SimWorld, alpha: float) -> float:
	return (world.step_index - 1.0 + alpha) * SimWorld.DT


## Seconds the run has gone on since the last frame. A finished run stands still; the figures play
## on in real time, so the last ones still fall and the winners lower their guns.
func _run_seconds(world: SimWorld, alpha: float, frame_seconds: float) -> float:
	var now := _time_of(world, alpha)
	var delta := now - _clock
	_clock = now
	if _is_over(world):
		delta = frame_seconds
	return clampf(delta, 0.0, LONGEST_FRAME)


static func _is_over(world: SimWorld) -> bool:
	return world.phase == SimWorld.Phase.LOST or world.phase == SimWorld.Phase.WON


func _choose_clip(world: SimWorld, delta: float, slid: float) -> void:
	_since_shot = 0.0 if not _shots.is_empty() else _since_shot + delta
	_sidestep_left = maxf(_sidestep_left - delta, 0.0)
	if delta > 0.0 and slid / delta > SIDESTEP_SPEED:
		_sidestep_left = SIDESTEP_SECONDS
	var runs := not _is_over(world) and (world.scroll_speed > 0.0 or _sidestep_left > 0.0)
	var aims := _since_shot < AIM_SECONDS
	const CLIP := SoldierModel.Clip
	if runs and aims:
		renderer.play(CLIP.RUN_AIM, CLIP.RUN_AIM_KICK)
	elif runs:
		renderer.play(CLIP.RUN, CLIP.RUN)
	elif aims:
		renderer.play(CLIP.AIM, CLIP.AIM_KICK)
	else:
		renderer.play(CLIP.IDLE, CLIP.IDLE)
	renderer.advance(delta)
	_stride += delta * (STEP_RATE if runs else 1.0) / renderer.model().seconds(renderer.clip())


func _turn_figures(world: SimWorld, delta: float) -> void:
	var frame := mapper.frame
	var n := frame.standing
	var drifts := _aim.update(world, delta, n, frame.x, frame.z)
	var turns := frame.turn
	if drifts.is_empty():
		for i in n:
			turns[i] = 0.0
		return
	for i in n:
		turns[i] = -atan(drifts[i])


func _animate() -> void:
	var frame := mapper.frame
	var ids := frame.id
	var since := frame.since
	for i in frame.count:
		var id := ids[i]
		var pace := 1.0 + (fposmod(id * PACE_STEP, 1.0) * 2.0 - 1.0) * PACE_SPREAD
		_phase[i] = fposmod(_stride * pace + id * PHASE_STEP, 1.0)
		var flash := _tint
		if since[i] < HIT_FLASH_SECONDS:
			var left := 1.0 - since[i] / HIT_FLASH_SECONDS
			flash = maxf(flash, HIT_FLASH * left * left)
		_flash[i] = flash


## Every shot kicks the figure nearest to the soldier who fired; one that fires for several
## soldiers in the same frame kicks once and has one flash.
func _fire(world: SimWorld) -> void:
	var frame := mapper.frame
	var figures := mapper.figures
	for shot in _shots:
		var type := int(shot.z)
		var slot := mapper.shooter_near(shot.x, shot.y, type, world.squad_x)
		if slot < 0 or slot >= frame.standing or frame.size[slot] < SHOOTS_FROM:
			continue
		if frame.kick[slot] == 1.0:
			continue
		frame.kick[slot] = 1.0
		# The next frames go on from here (ArmyFrame.fill).
		figures.kick[figures.slot_figure[slot]] = 1.0
		var drift := -tan(frame.turn[slot])
		_vfx.muzzle(_muzzle_of(slot), drift, FAN_FLASH if _fans[type] == 1 else 1.0)


## The mouth of figure `slot`'s gun as this frame draws it, in lane coordinates.
func _muzzle_of(slot: int) -> Vector3:
	var frame := mapper.frame
	var at := renderer.muzzle(_phase[slot], frame.kick[slot]) * frame.size[slot]
	at = at.rotated(Vector3.UP, frame.turn[slot])
	return at + Vector3(frame.x[slot], 0.0, frame.z[slot])
