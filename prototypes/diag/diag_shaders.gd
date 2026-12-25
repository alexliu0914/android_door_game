extends RefCounted
## The soldier shader's variants for the broken-soldiers hunt (P4-A6.1, P0). Each is the game's own
## shader text with one thing changed, so a mode that looks right names what is wrong. Prototype
## code: no game export holds this folder.

const FORMAL := preload("res://assets/infantry/r5/shaders/soldier.gdshader")
const PROTOTYPE := preload("res://prototypes/infantry/r5/shaders/r5_army.gdshader")

## Texels of a row of the bone texture.
const FIXED_ROWS := 76
const FLAT := "varying flat vec4 coat;"
const SMOOTH := "varying vec4 coat;"
const ARRAYS := "uniform vec3 coat_color[4] : source_color;\nuniform float coat_share[4];"
const ONE_COAT := "uniform vec3 coat_one : source_color;"
const PICK := "coat = vec4(coat_color[type], coat_share[type]);"
const PICK_ONE := "coat = type == 1 ? vec4(coat_one, 1.0) : vec4(1.0, 1.0, 1.0, 0.0);"
const CULL := "render_mode cull_back;"
const FRAGMENT := "void fragment() {\n"
const VERTEX := "void vertex() {\n"
const BLEND := "if (between_frames && part > 0.0) {"
const PLACE := "VERTEX = (vec4(v, 1.0) * m).xyz;"
const PLACE_BY_HAND := """highp vec4 rest = vec4(v, 1.0);
	VERTEX = vec3(dot(rest, m[0]), dot(rest, m[1]), dot(rest, m[2]));"""
const ROW := "int whole = int(row);"
const ROW_EXACT := "highp int whole = int(floor(row + 0.5));"
const NORMALS := """	NORMAL = (vec4(NORMAL, 0.0) * m).xyz;
	TANGENT = (vec4(TANGENT, 0.0) * m).xyz;
	BINORMAL = (vec4(BINORMAL, 0.0) * m).xyz;"""
const NORMALS_BY_HAND := """
	NORMAL = vec3(dot(NORMAL, m[0].xyz), dot(NORMAL, m[1].xyz), dot(NORMAL, m[2].xyz));
	TANGENT = vec3(dot(TANGENT, m[0].xyz), dot(TANGENT, m[1].xyz), dot(TANGENT, m[2].xyz));
	BINORMAL = vec3(
		dot(BINORMAL, m[0].xyz), dot(BINORMAL, m[1].xyz), dot(BINORMAL, m[2].xyz)
	);"""
const KICK := "kick = INSTANCE_CUSTOM.b;"
const ONCE := "once = vec2(COLOR.r + COLOR.g, COLOR.b);"
const FADE := "if (fade < 1.0) {"
const LAST := "	EMISSION = sqrt(EMISSION * EMISSION + haze * haze);\n"
const BACK_FACES := """	if (!FRONT_FACING) {
		ALBEDO = vec3(0.0);
		EMISSION = vec3(1.0, 0.0, 1.0);
	}
"""
const TYPE := "	int type = clamp(int(COLOR.a + 0.5), 0, 3);\n"
const SHOWN := "return dot(texelFetch(bones, ivec2(hide_column, int(row + 0.5)), 0), group);"
const BONES := "uniform sampler2D bones : filter_nearest, repeat_disable;\n"
## No bone texture at all: the mesh is already posed (diag_static.gd).
const VERTEX_STATIC := """void vertex() {
	int type = clamp(int(COLOR.a + 0.5), 0, 3);
	coat = vec4(coat_color[type], coat_share[type]);
	int first = int(CUSTOM0.r * 255.0 + 0.5);
	look = vec3(INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.a, first == head_bone ? 1.0 : dull);
}

"""

## Texts that were not found exactly once; the panel shows them and the tests want none.
var problems: PackedStringArray = []

var _made: Dictionary = {}


func static_pose() -> Shader:
	var code := FORMAL.code
	var from := code.find(VERTEX)
	var to := code.find(FRAGMENT)
	return _keep("static", code.left(from) + VERTEX_STATIC + code.substr(to))


func exact() -> Shader:
	return _changed(
		"exact",
		[
			[ROW, ROW_EXACT],
			[BLEND, "if (false) {"],
			[FADE, "if (false) {"],
			[KICK, "kick = 0.0;"],
			[ONCE, "once = vec2(0.0);"],
			[PLACE, PLACE_BY_HAND],
			[NORMALS, NORMALS_BY_HAND],
		]
	)


func no_flat() -> Shader:
	return _changed("no_flat", [[FLAT, SMOOTH]])


func no_arrays() -> Shader:
	return _changed("no_arrays", [[ARRAYS, ONE_COAT], [PICK, PICK_ONE]])


func neither() -> Shader:
	return _changed("neither", [[FLAT, SMOOTH], [ARRAYS, ONE_COAT], [PICK, PICK_ONE]])


## The unit type is read where the coat is painted. The vertex stage is then the prototype's.
func in_fragment() -> Shader:
	var pick := "\t" + PICK + "\n"
	return _changed(
		"in_fragment",
		[
			[FLAT + "\n", ""],
			[TYPE, ""],
			[pick, ""],
			[FRAGMENT, FRAGMENT + TYPE + pick.replace("coat = ", "vec4 coat = ")],
		]
	)


## The formal vertex stage with one pose from uniforms (fixed_rows) in place of the bone texture.
func without_texture() -> Shader:
	var swaps: Array = [
		[BONES, BONES + "uniform vec4 fixed_rows[%d];\n" % FIXED_ROWS],
		[SHOWN, "return dot(fixed_rows[hide_column], group);"],
	]
	for column: String in ["x", "x + 1", "x + 2"]:
		swaps.append(["texelFetch(bones, ivec2(%s, row), 0)" % column, "fixed_rows[%s]" % column])
	return _changed("without_texture", swaps)


## Back faces are painted: without that the inside of the far half would fill in for front faces
## that are still lost, and the soldier would look whole.
func two_sided() -> Shader:
	return _changed("two_sided", [[CULL, "render_mode cull_disabled;"], [LAST, LAST + BACK_FACES]])


## Writing the depth by hand makes the chip give up its early depth rejection.
func late_depth() -> Shader:
	return _changed("late_depth", [[FRAGMENT, FRAGMENT + "\tDEPTH = FRAGCOORD.z;\n"]])


func _changed(key: String, swaps: Array) -> Shader:
	var code := FORMAL.code
	for swap: Array in swaps:
		if code.count(swap[0]) != 1:
			problems.append("%s: %d x %s" % [key, code.count(swap[0]), swap[0]])
		code = code.replace(swap[0], swap[1])
	return _keep(key, code)


func _keep(key: String, code: String) -> Shader:
	if not _made.has(key):
		var shader := Shader.new()
		shader.code = code
		_made[key] = shader
	return _made[key]
