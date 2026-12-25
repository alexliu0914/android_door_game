extends Node
## Draws the running game's army with one of the diagnostic shaders. The game itself is untouched:
## only the shader on its own soldier material is swapped.

enum Mode {
	FORMAL,
	NO_BRANCHES,
	NO_BLEND,
	NO_FADE,
	NO_KICK,
	NO_ONCE,
	NO_SECOND,
	BRANCHES_ONLY,
	DOT,
	WHOLE_ROW,
	SAMPLED,
	SAMPLED_BRANCHES,
	WEIGHTED,
	FIVE,
	FIVE_FILTERED,
	TWO,
	TWO_FILTERED,
	TWO_WHOLE,
}

const Shaders := preload("res://prototypes/diag/diag_shaders.gd")
const Skinning := preload("res://prototypes/diag/diag_skinning.gd")
const Bank := preload("res://prototypes/infantry/r5/r5_bank.gd")
const SOURCE := "res://prototypes/infantry/r5/models/infantry_r5_%s.glb"
const LETTERS := "ABCDEFGHIJKLMNOPQR"
const TITLES: Array[String] = [
	"正式版",
	"上輪正常的",
	"去相鄰格",
	"去換動畫",
	"去後座",
	"去受擊",
	"固定雙骨",
	"只去分支",
	"只改內積",
	"只改取整",
	"改取樣",
	"濾波+分支",
	"分支改權重",
	"五姿勢",
	"五姿勢濾波",
	"兩姿勢",
	"兩姿勢濾波",
	"兩姿勢整格",
]

var mode: Mode = Mode.FORMAL
var lite: bool = false
var shaders := Shaders.new()

var _army: ArmyView
var _models: Array[SoldierModel] = []
var _smooth: ImageTexture


func setup(army: ArmyView) -> void:
	_army = army
	_models = [load(SoldierModel.STANDARD), load(SoldierModel.LITE)]
	_smooth = ImageTexture.create_from_image(_half_floats("standard"))
	choose(Mode.FORMAL)


func material() -> ShaderMaterial:
	return _army.renderer.material_override as ShaderMaterial


func title() -> String:
	return "%s %s" % [LETTERS[mode], TITLES[mode]]


func model() -> SoldierModel:
	return _models[int(lite)]


func choose(new_mode: Mode) -> void:
	mode = new_mode
	_army.renderer.set_model(model())
	material().shader = _shader()
	material().set_shader_parameter("bones_smooth", _smooth)


func set_lite(on: bool) -> void:
	lite = on
	choose(mode)


## The bone texture in half floats, which every phone can filter. From the art source, because
## reading a texture back from a phone's graphics chip could cost it its precision. Both models
## have the same rows.
func _half_floats(lod: String) -> Image:
	var bank := Bank.new()
	bank.setup(SOURCE % lod)
	var out := bank.image.duplicate() as Image
	out.convert(Image.FORMAT_RGBAH)
	return out


func _shader() -> Shader:
	const S := Shaders
	const K := Skinning
	var branches: Array = [S.NO_BLEND, S.NO_FADE, S.NO_KICK, S.NO_ONCE]
	var dots: Array = [S.PLACE_DOT, S.NORMALS_DOT]
	var swaps: Dictionary[Mode, Array] = {
		Mode.NO_BRANCHES: branches + dots + [S.WHOLE_ROW],
		Mode.NO_BLEND: [S.NO_BLEND],
		Mode.NO_FADE: [S.NO_FADE],
		Mode.NO_KICK: [S.NO_KICK],
		Mode.NO_ONCE: [S.NO_ONCE],
		Mode.NO_SECOND: [[S.SECOND, S.ALWAYS]],
		Mode.BRANCHES_ONLY: branches,
		Mode.DOT: dots,
		Mode.WHOLE_ROW: [S.WHOLE_ROW],
	}
	var skins: Dictionary[Mode, Array] = {
		Mode.FIVE: [K.ADD_SMOOTH, K.FIVE_POSES],
		Mode.FIVE_FILTERED: [K.ADD_FILTERED, K.FIVE_POSES],
		Mode.TWO: [K.ADD_SMOOTH, K.TWO_POSES],
		Mode.TWO_FILTERED: [K.ADD_FILTERED, K.TWO_POSES],
		Mode.TWO_WHOLE: [K.ADD_WHOLE, K.TWO_POSES],
	}
	if swaps.has(mode):
		return shaders.changed(Mode.find_key(mode), swaps[mode])
	if skins.has(mode):
		var parts: Array[String] = []
		parts.assign(skins[mode])
		return shaders.skinned(Mode.find_key(mode), parts)
	match mode:
		Mode.SAMPLED:
			return shaders.sampled()
		Mode.SAMPLED_BRANCHES:
			return shaders.filtered()
		Mode.WEIGHTED:
			return shaders.weighted()
	return Shaders.FORMAL
