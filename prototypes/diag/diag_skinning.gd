extends RefCounted
## Vertex stages for the soldier shader that never read a texture inside a branch (P4-A6.1, P0,
## second round). The first round showed that the phone draws the soldiers whole once the bone
## fetches are not conditional. Each text replaces everything from the bone helpers to fragment().

const FROM := "mat4 bone_row(int bone, int row) {"
const TO := "void fragment() {"

## Reads the three matrix rows of a bone at a fractional row of the texture and adds them.
const ADD_SMOOTH := """
void add_pose(inout vec4 a, inout vec4 b, inout vec4 c, int bone, float row, float share) {
	int x = bone * 3;
	int low = int(row);
	int high = min(low + 1, textureSize(bones, 0).y - 1);
	float part = row - float(low);
	float rest = (1.0 - part) * share;
	part *= share;
	a += texelFetch(bones, ivec2(x, low), 0) * rest + texelFetch(bones, ivec2(x, high), 0) * part;
	b += texelFetch(bones, ivec2(x + 1, low), 0) * rest;
	b += texelFetch(bones, ivec2(x + 1, high), 0) * part;
	c += texelFetch(bones, ivec2(x + 2, low), 0) * rest;
	c += texelFetch(bones, ivec2(x + 2, high), 0) * part;
}

"""
## The nearest whole row only.
const ADD_WHOLE := """
void add_pose(inout vec4 a, inout vec4 b, inout vec4 c, int bone, float row, float share) {
	int x = bone * 3;
	int whole = int(floor(row + 0.5));
	a += texelFetch(bones, ivec2(x, whole), 0) * share;
	b += texelFetch(bones, ivec2(x + 1, whole), 0) * share;
	c += texelFetch(bones, ivec2(x + 2, whole), 0) * share;
}

"""
## The sampler blends the two rows. It needs a texture it can filter: half floats.
const ADD_FILTERED := """uniform sampler2D bones_smooth : filter_linear, repeat_disable;

void add_pose(inout vec4 a, inout vec4 b, inout vec4 c, int bone, float row, float share) {
	vec2 texel = 1.0 / vec2(textureSize(bones_smooth, 0));
	vec2 at = vec2(float(bone * 3) + 0.5, row + 0.5) * texel;
	a += textureLod(bones_smooth, at, 0.0) * share;
	b += textureLod(bones_smooth, at + vec2(texel.x, 0.0), 0.0) * share;
	c += textureLod(bones_smooth, at + vec2(2.0 * texel.x, 0.0), 0.0) * share;
}

"""
## All five poses of the formal shader, always, each with its weight.
const FIVE_POSES := """void add_bone(
	inout vec4 a, inout vec4 b, inout vec4 c, int bone, float weight, vec4 rows, float kick, vec2 once
) {
	float keeps_loop = float((leg_bones >> bone) & 1) * (once.y < 0.0 ? 1.0 : 0.0);
	float single = abs(once.y) * (1.0 - keeps_loop) * weight;
	float loop = weight - single;
	add_pose(a, b, c, bone, rows.x, loop * fade * (1.0 - kick));
	add_pose(a, b, c, bone, rows.y, loop * fade * kick);
	add_pose(a, b, c, bone, rows.z, loop * (1.0 - fade) * (1.0 - kick));
	add_pose(a, b, c, bone, rows.w, loop * (1.0 - fade) * kick);
	add_pose(a, b, c, bone, once.x, single);
}

"""
## The loop and the one thing that matters most beside it: a one-shot clip, else the clip fading
## out, else the recoil.
const TWO_POSES := """void add_bone(
	inout vec4 a, inout vec4 b, inout vec4 c, int bone, float weight, vec4 rows, float kick, vec2 once
) {
	float keeps_loop = float((leg_bones >> bone) & 1) * (once.y < 0.0 ? 1.0 : 0.0);
	float single = abs(once.y) * (1.0 - keeps_loop);
	float other = single > 0.0 ? once.x : (fade < 1.0 ? rows.z : rows.y);
	float share = single > 0.0 ? single : (fade < 1.0 ? 1.0 - fade : kick);
	add_pose(a, b, c, bone, rows.x, weight * (1.0 - share));
	add_pose(a, b, c, bone, other, weight * share);
}

"""
const VERTEX := """void vertex() {
	float phase = animate ? INSTANCE_CUSTOM.g : 0.0;
	float kick = animate ? INSTANCE_CUSTOM.b : 0.0;
	vec2 once = animate ? vec2(COLOR.r + COLOR.g, COLOR.b) : vec2(0.0);
	int type = clamp(int(COLOR.a + 0.5), 0, 3);
	coat = vec4(coat_color[type], coat_share[type]);
	vec4 rows = vec4(clip_now.xz, clip_was.xz) + vec4(clip_now.yw, clip_was.yw) * phase;
	ivec4 slot = ivec4(CUSTOM0 * 255.0 + 0.5);
	look = vec3(INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.a, slot.r == head_bone ? 1.0 : dull);
	float seen_row = abs(once.y) > 0.5 ? once.x : (fade < 0.5 ? rows.z : rows.x);
	vec4 seen = texelFetch(bones, ivec2(hide_column, int(seen_row + 0.5)), 0);
	float shown = dot(seen, vec4(equal(ivec4(slot.a), ivec4(1, 2, 3, 4))));
	bool hidden = slot.a > 0 && shown < 0.5;
	vec4 rest = vec4(hidden ? hide_at[max(slot.a - 1, 0)] : VERTEX, 1.0);
	vec4 a = vec4(0.0);
	vec4 b = vec4(0.0);
	vec4 c = vec4(0.0);
	add_bone(a, b, c, slot.r, CUSTOM0.b, rows, kick, once);
	add_bone(a, b, c, slot.g, 1.0 - CUSTOM0.b, rows, kick, once);
	VERTEX = vec3(dot(rest, a), dot(rest, b), dot(rest, c));
	VERTEX.z += recoil * kick * smoothstep(recoil_heights.x, recoil_heights.y, VERTEX.y);
	NORMAL = vec3(dot(NORMAL, a.xyz), dot(NORMAL, b.xyz), dot(NORMAL, c.xyz));
	TANGENT = vec3(dot(TANGENT, a.xyz), dot(TANGENT, b.xyz), dot(TANGENT, c.xyz));
	BINORMAL = vec3(dot(BINORMAL, a.xyz), dot(BINORMAL, b.xyz), dot(BINORMAL, c.xyz));
}

"""


## `code` with its vertex stage replaced by the given texts.
static func with(code: String, parts: Array[String]) -> String:
	var from := code.find(FROM)
	return code.left(from) + "".join(parts) + VERTEX + code.substr(code.find(TO))
