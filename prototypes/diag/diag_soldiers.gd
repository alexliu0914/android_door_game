extends Node3D
## Draws the running game's army in one of the diagnostic modes. The game itself is untouched: the
## shader modes swap the shader on its own soldier material, the others hide its soldiers and draw
## the same ArmyFrame with something else. Runs after BattleApp has rendered the frame.

enum Mode {
	FORMAL,
	STATIC,
	ONE_FRAME,
	EXACT,
	PROTOTYPE,
	BOXES,
	NO_FLAT,
	NO_ARRAYS,
	NEITHER,
	OLD_SHADER,
	TWO_SIDED,
	LATE_DEPTH,
	IN_FRAGMENT,
	WITHOUT_TEXTURE,
}

const Shaders := preload("res://prototypes/diag/diag_shaders.gd")
const Static := preload("res://prototypes/diag/diag_static.gd")
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const OldRenderer := preload("res://prototypes/infantry/r5/r5_renderer.gd")
const OLD_MODEL := "res://prototypes/infantry/r5/models/infantry_r5_%s.glb"

const LETTERS := "ABCDEFGHIJKLMN"
const TITLES: Array[String] = [
	"正式版",
	"不用 VAT 站立",
	"VAT 固定一格",
	"整格不混合",
	"R5-3 原型",
	"方塊",
	"正式去 flat",
	"正式去陣列",
	"去兩者",
	"原型 shader",
	"雙面,背面洋紅",
	"正式寫深度",
	"染色移到片段",
	"姿勢改讀陣列",
]

var mode: Mode = Mode.FORMAL
var lite: bool = false
var shaders := Shaders.new()

var _army: ArmyView
var _models: Array[SoldierModel] = []
var _posed: Array[ArrayMesh] = [null, null]
var _banks: Array[Bank] = [null, null]
var _old: OldRenderer
var _boxes: MultiMeshInstance3D
var _once := PackedByteArray()
var _once_frame := PackedFloat32Array()


func setup(army: ArmyView) -> void:
	_army = army
	_models = [load(SoldierModel.STANDARD), load(SoldierModel.LITE)]
	_once.resize(ArmyFrame.CAPACITY)
	_once_frame.resize(ArmyFrame.CAPACITY)
	material().set_shader_parameter("coat_one", SoldierRenderer.COATS[1])
	_boxes = _make_boxes()
	add_child(_boxes)
	choose(Mode.FORMAL)


func material() -> ShaderMaterial:
	return _army.renderer.material_override as ShaderMaterial


func title() -> String:
	return "%s %s" % [LETTERS[mode], TITLES[mode]]


func model() -> SoldierModel:
	return _models[int(lite)]


func choose(new_mode: Mode) -> void:
	mode = new_mode
	var game := _army.renderer
	game.set_model(model())
	game.multimesh.mesh = _pose() if mode == Mode.STATIC else model().mesh
	game.visible = mode != Mode.PROTOTYPE and mode != Mode.BOXES
	material().shader = _shader()
	material().set_shader_parameter("animate", mode != Mode.ONE_FRAME)
	if mode == Mode.WITHOUT_TEXTURE:
		material().set_shader_parameter("fixed_rows", _standing_rows())
	_boxes.visible = mode == Mode.BOXES
	if mode == Mode.PROTOTYPE:
		_prepare_old()
	if _old != null:
		_old.visible = mode == Mode.PROTOTYPE


func set_lite(on: bool) -> void:
	lite = on
	choose(mode)


## Call once a frame, after the game has drawn.
func render() -> void:
	var frame := _army.mapper.frame
	if mode == Mode.BOXES:
		_draw_boxes(frame)
	elif mode == Mode.PROTOTYPE:
		_draw_old(frame)


func _shader() -> Shader:
	var made: Dictionary[Mode, Callable] = {
		Mode.STATIC: shaders.static_pose,
		Mode.EXACT: shaders.exact,
		Mode.NO_FLAT: shaders.no_flat,
		Mode.NO_ARRAYS: shaders.no_arrays,
		Mode.NEITHER: shaders.neither,
		Mode.TWO_SIDED: shaders.two_sided,
		Mode.LATE_DEPTH: shaders.late_depth,
		Mode.IN_FRAGMENT: shaders.in_fragment,
		Mode.WITHOUT_TEXTURE: shaders.without_texture,
	}
	if made.has(mode):
		return made[mode].call()
	return Shaders.PROTOTYPE if mode == Mode.OLD_SHADER else Shaders.FORMAL


func _pose() -> ArrayMesh:
	var i := int(lite)
	if _posed[i] == null:
		_posed[i] = Static.pose(model(), _bank().image, SoldierModel.Clip.IDLE)
	return _posed[i]


## The first row of the standing clip, as the bone texture holds it.
func _standing_rows() -> PackedVector4Array:
	var out := PackedVector4Array()
	var row := model().clip_row[SoldierModel.Clip.IDLE]
	for x in Shaders.FIXED_ROWS:
		var c := _bank().image.get_pixel(x, row)
		out.append(Vector4(c.r, c.g, c.b, c.a))
	return out


func _bank() -> Bank:
	var i := int(lite)
	if _banks[i] == null:
		_banks[i] = Bank.new()
		_banks[i].setup(OLD_MODEL % ("lite" if lite else "standard"))
	return _banks[i]


## The prototype's own chain, from its GLB to its MultiMesh node.
func _prepare_old() -> void:
	if _old == null:
		_old = OldRenderer.new()
		add_child(_old)
		_old.setup(_bank(), ArmyFrame.CAPACITY)
		_old.set_process(false)
		_old.lift.resize(ArmyFrame.CAPACITY)
		_old.turn.resize(ArmyFrame.CAPACITY)
	else:
		_old.set_bank(_bank())


func _draw_old(frame: ArmyFrame) -> void:
	var game := _army.renderer
	_old.recoil = game.recoil
	# Both models hold the same rows, so the clip and its cross-fade carry over as they are.
	for key: String in ["clip_now", "clip_was", "fade", "flash_color"]:
		_old.set_param(key, material().get_shader_parameter(key))
	var hit_seconds := model().seconds(SoldierModel.Clip.HIT)
	for i in frame.count:
		var since := frame.since[i]
		var once := OldRenderer.ONCE_NONE
		if i >= frame.standing and since < ArmyFigures.NEVER:
			once = OldRenderer.ONCE_DEFEAT
		elif i < frame.standing and since < hit_seconds:
			once = OldRenderer.ONCE_HIT
		_once[i] = once
		_once_frame[i] = minf(since * SoldierModel.FPS, 1000.0)
		_old.lift[i] = frame.y[i]
		_old.turn[i] = frame.turn[i]
	_old.draw(
		frame.count,
		frame.x,
		frame.z,
		_army._flash,
		_army._phase,
		frame.kick,
		frame.size,
		_once,
		_once_frame
	)


func _make_boxes() -> MultiMeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.36, 0.85, 0.3)
	var look := StandardMaterial3D.new()
	look.albedo_color = Color(0.2, 0.45, 0.95)
	mesh.material = look
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = ArmyFrame.CAPACITY
	mm.mesh = mesh
	var out := MultiMeshInstance3D.new()
	out.multimesh = mm
	out.custom_aabb = SoldierRenderer.BOUNDS
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out


func _draw_boxes(frame: ArmyFrame) -> void:
	var mm := _boxes.multimesh
	mm.visible_instance_count = frame.count
	for i in frame.count:
		var size := frame.size[i]
		var basis := Basis(Vector3.UP, frame.turn[i]).scaled(Vector3.ONE * size)
		var at := Vector3(frame.x[i], frame.y[i] + 0.425 * size, frame.z[i])
		mm.set_instance_transform(i, Transform3D(basis, at))
