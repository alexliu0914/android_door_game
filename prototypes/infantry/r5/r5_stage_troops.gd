extends Node3D
## Turns the figures of r5_army.gd into what the renderers draw: the clip everybody plays, each
## one's step phase, recoil, hits, the fallen and those growing in, contact shadows, and the shots
## that leave the drawn guns. One draw call for the soldiers and one for the shadows; no nodes per
## soldier and nothing allocated per frame.
## A soldier's phase and pace come from its id alone, so nobody jumps when others join or fall.

enum Anim { IDLE, RUN, SHOOT, RUN_SHOOT, HIT, DEFEAT }

const Army := preload("res://prototypes/infantry/r5/r5_army.gd")
const Bullets := preload("res://prototypes/infantry/r5/r5_bullets.gd")
const Models := preload("res://prototypes/infantry/r5/r5_stage_models.gd")
const Renderer := preload("res://prototypes/infantry/r5/r5_renderer.gd")
const Shadows := preload("res://prototypes/infantry/r5/r5_contact_shadows.gd")
const OldRenderer := preload("res://prototypes/infantry/infantry_renderer.gd")
const R2_SHADER := preload("res://prototypes/infantry/shaders/infantry_r2.gdshader")

const CAPACITY := Army.Frame.DRAW_CAPACITY
const FPS := 30.0
## Loop clip and its full recoil twin for each Anim. Aim and AimKick rather than the authored
## Shoot: each soldier recoils at its own shots. Hits and falls play on top of a loop.
const CLIPS: Array[Array] = [
	["Idle", ""],
	["Run", ""],
	["Aim", "AimKick"],
	["RunAim", "RunAimKick"],
	["Aim", ""],
	["Aim", ""],
]
## How much one soldier's pace may differ from the average, so the army drifts out of step.
const PACE_SPREAD := 0.05
## Irrational steps give every id its own well spread phase without any random numbers.
const PHASE_STEP := 0.6180339887
const PACE_STEP := 0.7548776662
const REPLAY_STEP := 0.5698402910
## Showing Hit or Defeat on everybody: seconds from one start to the next.
const HIT_EVERY := 0.9
const DEFEAT_EVERY := 2.2
## Before it falls the next one grows in and is seen standing.
const DEFEAT_AFTER := 0.5
## The white of a hit is gone before the clip leans furthest back (its third frame).
const FLASH_SECONDS := 0.07
const FLASH := 0.5
## A figure smaller than this has not really arrived and fires no visible shot.
const SHOOTS_FROM := 0.4
## How far a shot throws a soldier back, in metres. Every man of a small squad and a volley show it
## in full; in a crowd that fires at random as much would shimmer, so there it is less.
const RECOIL := 0.06
const RECOIL_IN_CROWD := 0.03
const SQUAD_FIGURES := 40.0
const CROWD_FIGURES := 150.0
## R2 has no skeleton: its step pace (infantry_stage.gd), and how it falls over backwards.
const R2_RUN_PACE := 2.3
const R2_IDLE_PACE := 0.3
const R2_FALL_SECONDS := 0.45
const R2_FALL_ANGLE := 1.45

var anim: Anim = Anim.RUN_SHOOT
## Name of a clip to play as it was authored, instead of the anim's; for looking at one clip.
var authored: String = ""
## Playback of the running clips; the feet of the clip fit a road moving at 2.2 m/s.
var step_rate: float = 1.4
var shadow: bool = true
## Hit and Defeat replays start together or one after another.
var in_step: bool = false
## Drawn last frame, the fallen included, and how many of them were fallen.
var drawn: int = 0
var fallen: int = 0

var _models: Models
var _model: Models.Model = Models.Model.R2
var _r5: Renderer
var _r2: OldRenderer
var _shadows: Shadows
var _r2_muzzle := Vector3.ZERO
var _run: float = 0.0
var _aim: float = 0.0
var _stride: float = 0.0
var _first_id: int = 0
var _clock: float = 0.0
var _x := PackedFloat32Array()
var _z := PackedFloat32Array()
var _flash := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _kick := PackedFloat32Array()
var _size := PackedFloat32Array()
var _lift := PackedFloat32Array()
var _turn := PackedFloat32Array()
var _once := PackedByteArray()
var _once_frame := PackedFloat32Array()


func setup(models: Models) -> void:
	_models = models
	for array: Variant in [_x, _z, _flash, _phase, _kick, _size, _lift, _turn, _once, _once_frame]:
		array.resize(CAPACITY)
	_r2 = OldRenderer.new()
	_r2.name = "R2"
	add_child(_r2)
	var shaders: Array[Shader] = [R2_SHADER]
	_r2.setup(models.old.r2_mesh(1, false), CAPACITY, shaders, models.old.r2_shader_params())
	_r2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var at: Array = models.old.stats["r2"]["muzzle"]
	_r2_muzzle = Vector3(at[0], at[1], at[2])
	_shadows = Shadows.new()
	_shadows.name = "SoldierShadows"
	add_child(_shadows)
	_shadows.setup(CAPACITY)


## The R5 renderer, or null as long as no R5 model has been shown.
func r5() -> Renderer:
	return _r5


func r2() -> OldRenderer:
	return _r2


func shows_r5() -> bool:
	return _model != Models.Model.R2


## Swaps the model under the same figures: places, phases and clips go on.
func set_model(model: Models.Model) -> void:
	_model = model
	var bank := _models.bank(model)
	if bank != null and _r5 == null:
		_r5 = Renderer.new()
		_r5.name = "R5"
		add_child(_r5)
		_r5.setup(bank, CAPACITY)
	elif bank != null:
		_r5.set_bank(bank)
	_r2.visible = bank == null
	if _r5 != null:
		_r5.visible = bank != null


## Everybody back to the first moment of the clip, each with the head start its id gives it. An
## army that starts afresh goes on numbering, so ids count from its first figure's: the same
## start then looks the same every time.
func rewind(army: Army) -> void:
	_first_id = army.frame.id[0] if army.frame.figure_count > 0 else 0
	_stride = 0.0
	_clock = 0.0
	_run = 1.0 if _runs() else 0.0
	_aim = 1.0 if _aims() else 0.0


## The step phase of figure i as last drawn, for tests.
func phase_of(i: int) -> float:
	return _phase[i]


func draw(army: Army, delta: float) -> void:
	_clock += delta
	_run = move_toward(_run, 1.0 if _runs() else 0.0, delta * 4.0)
	_aim = move_toward(_aim, 1.0 if _aims() else 0.0, delta / 0.18)
	_stride += delta * _pace()
	_fill_standing(army)
	_fill_fallen(army)
	if shows_r5():
		var crowd := 0.0
		if not army.real.volley:
			crowd = smoothstep(SQUAD_FIGURES, CROWD_FIGURES, float(drawn))
		_r5.recoil = lerpf(RECOIL, RECOIL_IN_CROWD, crowd)
		_r5.lift = _lift
		_r5.turn = _turn
		_r5.lifted_from = drawn - fallen
		_r5.draw(drawn, _x, _z, _flash, _phase, _kick, _size, _once, _once_frame)
	else:
		_draw_r2()
	_shadows.visible = shadow
	if shadow:
		_shadows.draw(drawn, _x, _z, _size)


## Sends off this frame's shots, each from the gun of the figure that stands for its soldier.
## Call after draw(), so gun and bullet agree.
func fire(army: Army, bullets: Bullets) -> void:
	var real := army.real
	var clips: Array = CLIPS[anim]
	var calm := _models.muzzles(_model, clips[0])
	var kicked := _models.muzzles(_model, clips[1])
	if kicked.is_empty():
		kicked = calm
	for k in real.shot_count:
		var i := army.figure_of(real.shots[k])
		var size := _size[i]
		if size < SHOOTS_FROM:
			continue
		var at := _r2_muzzle
		if not calm.is_empty():
			var frame := roundi(_phase[i] * (calm.size() - 1))
			at = calm[frame].lerp(kicked[frame], _kick[i])
			at.z += _r5.recoil_at(at.y, _kick[i])
		bullets.fire(Vector3(_x[i] + at.x * size, at.y * size, _z[i] + at.z * size))


## Share of white so long after a hit; below 0 seconds it is still to come.
static func flash_after(seconds: float) -> float:
	if seconds < 0.0 or seconds >= FLASH_SECONDS:
		return 0.0
	var left := 1.0 - seconds / FLASH_SECONDS
	return FLASH * left * left


func _runs() -> bool:
	return anim == Anim.RUN or anim == Anim.RUN_SHOOT


func _aims() -> bool:
	return anim != Anim.IDLE and anim != Anim.RUN


## Phase cycles per second.
func _pace() -> float:
	if not shows_r5():
		return lerpf(R2_IDLE_PACE, R2_RUN_PACE, _run)
	if authored.is_empty():
		_r5.set_clip(CLIPS[anim][0], CLIPS[anim][1])
	else:
		_r5.set_clip(authored)
	return (step_rate if _runs() else 1.0) / _r5.clip_seconds()


func _phase_for(id: int) -> float:
	var pace := 1.0 + (fposmod(id * PACE_STEP, 1.0) - 0.5) * 2.0 * PACE_SPREAD
	return fposmod(_stride * pace + id * PHASE_STEP, 1.0)


func _fill_standing(army: Army) -> void:
	var f := army.frame
	var from_x := f.x
	var from_z := f.z
	var ids := f.id
	var scales := f.scale
	var kicks := f.kick
	var hits := f.hit
	var hit_seconds := 8.0 / FPS
	drawn = mini(f.draw_count, CAPACITY)
	for i in drawn:
		var id := ids[i] - _first_id
		_x[i] = from_x[i]
		_z[i] = from_z[i]
		_size[i] = scales[i]
		_kick[i] = kicks[i]
		_phase[i] = _phase_for(id)
		var since := hits[i]
		_flash[i] = flash_after(since)
		if since < hit_seconds:
			_once[i] = Renderer.ONCE_HIT
			_once_frame[i] = since * FPS
		else:
			_once[i] = Renderer.ONCE_NONE
	if anim >= Anim.HIT:
		_replay(ids)


## Hit or Defeat over and over on everybody.
func _replay(ids: PackedInt32Array) -> void:
	var falls := anim == Anim.DEFEAT
	var every := DEFEAT_EVERY if falls else HIT_EVERY
	for i in drawn:
		var head_start := (
			0.0 if in_step else fposmod((ids[i] - _first_id) * REPLAY_STEP, 1.0) * every
		)
		var since := fposmod(_clock + head_start, every)
		if falls:
			# The next one grows in where the last one lay.
			_size[i] *= minf(minf(since, every - since) * 8.0 + 0.001, 1.0)
			since -= DEFEAT_AFTER
		_flash[i] = flash_after(since)
		_once_frame[i] = maxf(since, 0.0) * FPS
		_once[i] = Renderer.ONCE_DEFEAT if falls else Renderer.ONCE_HIT
		if since < 0.0:
			_once[i] = Renderer.ONCE_NONE


func _fill_fallen(army: Army) -> void:
	var g := army.figures
	fallen = mini(g.fall_count, CAPACITY - drawn)
	for k in fallen:
		var i := drawn + k
		_x[i] = g.fall_x[k]
		_z[i] = g.fall_z[k]
		_size[i] = g.fall_scale(k)
		_kick[i] = 0.0
		_phase[i] = _phase_for(g.fall_id[k] - _first_id)
		_flash[i] = flash_after(g.fall_time[k])
		_lift[i] = g.fall_y[k]
		_turn[i] = g.fall_turn[k]
		_once[i] = Renderer.ONCE_DEFEAT
		_once_frame[i] = g.fall_time[k] * FPS
	drawn += fallen


## R2's renderer knows one size for all and no falling, so those few are placed by hand.
func _draw_r2() -> void:
	_r2.set_param("aim", _aim)
	_r2.draw(drawn, _x, _z, _flash, _phase, _run, _kick, 1.0)
	for i in drawn:
		var falls := _once[i] == Renderer.ONCE_DEFEAT
		if _size[i] >= 1.0 and not falls:
			continue
		var turn := Basis.IDENTITY
		if falls:
			var part := minf(_once_frame[i] / FPS / R2_FALL_SECONDS, 1.0)
			turn = Basis(Vector3.RIGHT, R2_FALL_ANGLE * part * part)
		var up := 0.0
		if i >= drawn - fallen:
			up = _lift[i]
			turn = Basis(Vector3.UP, _turn[i]) * turn
		var place := Transform3D(turn.scaled(Vector3.ONE * _size[i]), Vector3(_x[i], up, _z[i]))
		_r2.multimesh.set_instance_transform(i, place)
