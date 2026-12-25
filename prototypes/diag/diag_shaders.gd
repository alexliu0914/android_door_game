extends RefCounted
## The soldier shader's variants for the broken-soldiers hunt (P4-A6.1, P0, second round). The
## first round (docs/acceptance/P4A6_1_broken_soldiers.md) cleared the coat, the prototype and the
## data; a shader without the blending branches was whole. Here each branch goes alone, and the
## candidates for a fix keep the whole movement. No game export holds this folder.

const Skinning := preload("res://prototypes/diag/diag_skinning.gd")
const FORMAL := preload("res://assets/infantry/r5/shaders/soldier.gdshader")

const BLEND := "if (between_frames && part > 0.0) {"
const FADE := "if (fade < 1.0) {"
const KICK := "kick = INSTANCE_CUSTOM.b;"
const ONCE := "once = vec2(COLOR.r + COLOR.g, COLOR.b);"
const SECOND := "if (CUSTOM0.b < 0.998) {"
const ROW := "int whole = int(row);"
const PLACE := "VERTEX = (vec4(v, 1.0) * m).xyz;"
const NORMALS := """	NORMAL = (vec4(NORMAL, 0.0) * m).xyz;
	TANGENT = (vec4(TANGENT, 0.0) * m).xyz;
	BINORMAL = (vec4(BINORMAL, 0.0) * m).xyz;"""
const NEVER := "if (false) {"
const ALWAYS := "if (true) {"
const NO_BLEND: Array = [BLEND, NEVER]
const NO_FADE: Array = [FADE, NEVER]
const NO_KICK: Array = [KICK, "kick = 0.0;"]
const NO_ONCE: Array = [ONCE, "once = vec2(0.0);"]
const WHOLE_ROW: Array = [ROW, "int whole = int(floor(row + 0.5));"]
const PLACE_DOT: Array = [
	PLACE,
	"vec4 rest = vec4(v, 1.0);\n\tVERTEX = vec3(dot(rest, m[0]), dot(rest, m[1]), dot(rest, m[2]));"
]
const NORMALS_DOT: Array = [
	NORMALS,
	"""	NORMAL = vec3(dot(NORMAL, m[0].xyz), dot(NORMAL, m[1].xyz), dot(NORMAL, m[2].xyz));
	TANGENT = vec3(dot(TANGENT, m[0].xyz), dot(TANGENT, m[1].xyz), dot(TANGENT, m[2].xyz));
	BINORMAL = vec3(
		dot(BINORMAL, m[0].xyz), dot(BINORMAL, m[1].xyz), dot(BINORMAL, m[2].xyz)
	);"""
]
const FETCHES: Array[String] = ["ivec2(x, row)", "ivec2(x + 1, row)", "ivec2(x + 2, row)"]
const POSE_FROM := "	mat4 m = bone_at(bone, rows.x);\n	if (kick > 0.0) {"
const POSE_TO := "	return m;\n}\n\nvoid vertex() {"
## The formal blending with every branch turned into a weight.
const POSE_WEIGHTED := """	mat4 m = bone_at(bone, rows.x);
	m += (bone_at(bone, rows.y) - m) * kick;
	mat4 old = bone_at(bone, rows.z);
	old += (bone_at(bone, rows.w) - old) * kick;
	m = old + (m - old) * fade;
	float keeps_loop = float((leg_bones >> bone) & 1) * (once.y < 0.0 ? 1.0 : 0.0);
	m += (bone_at(bone, once.x) - m) * abs(once.y) * (1.0 - keeps_loop);
"""

const FILTERED_BONE := """uniform sampler2D bones_smooth : filter_linear, repeat_disable;

mat4 bone_at(int bone, float row) {
	vec2 texel = 1.0 / vec2(textureSize(bones_smooth, 0));
	vec2 at = vec2(float(bone * 3) + 0.5, row + 0.5) * texel;
	return mat4(
		textureLod(bones_smooth, at, 0.0),
		textureLod(bones_smooth, at + vec2(texel.x, 0.0), 0.0),
		textureLod(bones_smooth, at + vec2(2.0 * texel.x, 0.0), 0.0),
		vec4(0.0)
	);
}

"""

## Texts that were not found exactly once; the panel shows them and the tests want none.
var problems: PackedStringArray = []

var _made: Dictionary = {}


## The variant's shader; `swaps` are [text, its replacement] pairs in the formal code.
func changed(key: String, swaps: Array) -> Shader:
	var code := FORMAL.code
	for swap: Array in swaps:
		if code.count(swap[0]) != 1:
			problems.append("%s: %d x %s" % [key, code.count(swap[0]), swap[0]])
		code = code.replace(swap[0], swap[1])
	return _keep(key, code)


## textureLod at the texel's middle in place of texelFetch, the branches as they are.
func sampled() -> Shader:
	var swaps: Array = []
	for at in FETCHES:
		swaps.append(
			[
				"texelFetch(bones, %s, 0)" % at,
				"textureLod(bones, (vec2(%s) + 0.5) / vec2(textureSize(bones, 0)), 0.0)" % at
			]
		)
	return changed("sampled", swaps)


## The sampler blends the neighbouring rows, the other branches as they are.
func filtered() -> Shader:
	var code := FORMAL.code
	var from := code.find("mat4 bone_row(")
	var helpers := code.substr(from, code.find("float shown_at(") - from)
	return changed("filtered", [[helpers, FILTERED_BONE]])


## The formal shader with its branches turned into weights and nothing else.
func weighted() -> Shader:
	var code := FORMAL.code
	var from := code.find(POSE_FROM)
	var pose := code.substr(from, code.find(POSE_TO) - from)
	return changed("weighted", [[pose, POSE_WEIGHTED], [BLEND, ALWAYS], [SECOND, ALWAYS]])


func skinned(key: String, parts: Array[String]) -> Shader:
	return _keep(key, Skinning.with(FORMAL.code, parts))


func _keep(key: String, code: String) -> Shader:
	if not _made.has(key):
		var shader := Shader.new()
		shader.code = code
		_made[key] = shader
	return _made[key]
