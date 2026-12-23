// The soldiers (P4-A6.1; look approved in P4-A6.0-R5-3, D34), drawn by MultiMesh with real skinned
// clips. The bones come from the texture of a SoldierModel: one row per frame, three texels per
// bone (the rows of a 3x4 matrix, rest pose to game space) and one last texel saying which
// hideable bones show.
//
// Per instance, eight half floats (view/army/soldier_renderer.gd fills them):
//   INSTANCE_CUSTOM  r hit flash 0..1 | g clip phase in cycles 0..1 | b recoil 0..1 | a brightness
//   COLOR            r first row of a one-shot clip | g its frame | b its weight, negative when
//                    the legs keep the loop | a unit type
// Per vertex: CUSTOM0 holds two bones, a weight and the hide group, each / 255.
//
// Godot's Compatibility renderer takes ALBEDO and EMISSION as display values and makes them
// linear only after fragment(); light() works on linear ones. So a share of 0.3 below adds about
// 0.07 of light, and textures arrive here exactly as painted.
shader_type spatial;
render_mode cull_back;

uniform sampler2D bones : filter_nearest, repeat_disable;
uniform int hide_column = 0;
// Where a hidden hand's vertices go in the rest pose: its joint, so its triangles have no area.
uniform vec3 hide_at[4];
// Bit n is set when bone n belongs to the legs.
uniform int leg_bones = 0;
// Loop clips: first row, frames, then the same clip at full recoil.
uniform vec4 clip_now = vec4(0.0, 1.0, 0.0, 1.0);
uniform vec4 clip_was = vec4(0.0, 1.0, 0.0, 1.0);
// Share of clip_now; below 1 while cross-fading from clip_was.
uniform float fade = 1.0;
uniform bool animate = true;
uniform bool between_frames = true;
// Metres a shot throws the upper body back on top of the clip, whose own recoil is lost at the
// size a soldier has on the phone. The feet stay where they are.
uniform float recoil = 0.0;
uniform vec2 recoil_heights = vec2(0.15, 0.6);

uniform sampler2D base_map : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool use_normal_map = true;
uniform float normal_depth = 1.0;

uniform vec3 flash_color : source_color = vec3(1.0);
// The sun reaches this far round to the shaded side; 0 is plain Lambert.
uniform float wrap = 0.55;
// Share of the sun kept. With the scene's ambient at 0.39 a full sun clips white (as in R2).
uniform float sun = 0.6;
// Light from all round, a little less from below, as a share of the surface colour. Warm,
// against the scene's bluish ambient that greys cream and skin.
uniform vec3 fill = vec3(0.31, 0.29, 0.26);
// A second lamp from the camera, only where the sun does not reach: the studio pictures the
// owner approved light the face from the front, while the game's sun stands behind the army.
uniform float lamp = 0.5;
// Half way between the eye and that lamp, in view space: where its highlight sits.
const vec3 LAMP_HALF = vec3(0.31, 0.42, 0.853);
uniform float ao_strength = 0.9;
uniform float gloss = 1.35;
// The sky's reflection on whatever is smooth: a trace everywhere, more towards the outline. It
// takes the ink out of the blues and lifts helmets off the road.
uniform float sheen = 0.85;
uniform float rim = 0.7;
uniform vec3 rim_color = vec3(0.8, 0.89, 1.0);
// Metal shows a made-up sky and ground instead of a reflection probe.
uniform float metal_dark = 0.8;
uniform float metal_shine = 0.84;
uniform vec3 metal_sky = vec3(1.0, 0.98, 0.9);
uniform vec3 metal_ground = vec3(0.1, 0.07, 0.05);

// The head carries the helmet, whose clear coat no texture holds; cloth and leather are duller.
uniform int head_bone = -1;
uniform float dull = 0.6;

// The coat of each unit type until it has a model of its own: how much of the blue cloth turns to
// this colour. Type 0, the rifleman, keeps the approved blue.
uniform vec3 coat_color[4] : source_color;
uniform float coat_share[4];

// Hit flash, brightness, share of the gloss.
varying vec3 look;
varying flat vec4 coat;

mat4 bone_row(int bone, int row) {
	int x = bone * 3;
	return mat4(
		texelFetch(bones, ivec2(x, row), 0),
		texelFetch(bones, ivec2(x + 1, row), 0),
		texelFetch(bones, ivec2(x + 2, row), 0),
		vec4(0.0)
	);
}

// The matrix of a bone at a fractional row. The rows are the columns of the mat4, so vectors
// multiply from the left.
mat4 bone_at(int bone, float row) {
	int whole = int(row);
	float part = row - float(whole);
	mat4 m = bone_row(bone, whole);
	if (between_frames && part > 0.0) {
		m += (bone_row(bone, whole + 1) - m) * part;
	}
	return m;
}

float shown_at(vec4 group, float row) {
	return dot(texelFetch(bones, ivec2(hide_column, int(row + 0.5)), 0), group);
}

// rows: now, now at full recoil, was, was at full recoil; once: row, weight (signed).
mat4 bone_pose(int bone, vec4 rows, float kick, vec2 once) {
	mat4 m = bone_at(bone, rows.x);
	if (kick > 0.0) {
		m += (bone_at(bone, rows.y) - m) * kick;
	}
	if (fade < 1.0) {
		mat4 old = bone_at(bone, rows.z);
		if (kick > 0.0) {
			old += (bone_at(bone, rows.w) - old) * kick;
		}
		m = old + (m - old) * fade;
	}
	bool keeps_loop = once.y < 0.0 && ((leg_bones >> bone) & 1) == 1;
	if (once.y != 0.0 && !keeps_loop) {
		m += (bone_at(bone, once.x) - m) * abs(once.y);
	}
	return m;
}

void vertex() {
	float phase = 0.0;
	float kick = 0.0;
	vec2 once = vec2(0.0);
	if (animate) {
		phase = INSTANCE_CUSTOM.g;
		kick = INSTANCE_CUSTOM.b;
		once = vec2(COLOR.r + COLOR.g, COLOR.b);
	}
	int type = clamp(int(COLOR.a + 0.5), 0, 3);
	coat = vec4(coat_color[type], coat_share[type]);
	vec4 rows = vec4(clip_now.xz, clip_was.xz) + vec4(clip_now.yw, clip_was.yw) * phase;
	ivec4 slot = ivec4(CUSTOM0 * 255.0 + 0.5);
	look = vec3(INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.a, slot.r == head_bone ? 1.0 : dull);
	vec3 v = VERTEX;
	if (slot.a > 0) {
		vec4 group = vec4(equal(ivec4(slot.a), ivec4(1, 2, 3, 4)));
		float shown = shown_at(group, rows.x);
		if (fade < 0.5) {
			shown = shown_at(group, rows.z);
		}
		if (abs(once.y) > 0.5) {
			shown = shown_at(group, once.x);
		}
		if (shown < 0.5) {
			v = hide_at[slot.a - 1];
		}
	}
	mat4 m = bone_pose(slot.r, rows, kick, once);
	if (CUSTOM0.b < 0.998) {
		m += (bone_pose(slot.g, rows, kick, once) - m) * (1.0 - CUSTOM0.b);
	}
	VERTEX = (vec4(v, 1.0) * m).xyz;
	VERTEX.z += recoil * kick * smoothstep(recoil_heights.x, recoil_heights.y, VERTEX.y);
	// The blended matrix, not its inverse transpose: the bones never stretch, and the engine
	// normalises all three.
	NORMAL = (vec4(NORMAL, 0.0) * m).xyz;
	TANGENT = (vec4(TANGENT, 0.0) * m).xyz;
	BINORMAL = (vec4(BINORMAL, 0.0) * m).xyz;
}

void fragment() {
	vec3 tint = texture(base_map, UV).rgb * look.y;
	// The uniform and the navy helmet are the only blues of the texture; skin, cream, leather and
	// the orange cape have more red than blue and stay as they are.
	float blue = smoothstep(0.02, 0.16, tint.b - tint.r) * coat.a;
	tint = mix(tint, coat.rgb * (tint.b * 1.4 + 0.12), blue);
	vec3 orm = texture(orm_map, UV).rgb;
	vec3 n = normalize(NORMAL);
	if (use_normal_map) {
		vec3 bump = vec3((texture(normal_map, UV).xy * 2.0 - 1.0) * normal_depth, 0.0);
		bump.z = sqrt(max(0.0, 1.0 - dot(bump.xy, bump.xy)));
		n = normalize(TANGENT * bump.x + BINORMAL * bump.y + NORMAL * bump.z);
	}
	NORMAL = n;
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float occlusion = mix(1.0, orm.r, ao_strength);
	float sky = mix(0.8, 1.0, dot(n, up) * 0.5 + 0.5);
	float across = dot(n, VIEW);
	// The mirrored direction's height: reflect(-VIEW, n) dot up, without the reflect.
	float mirrored = 2.0 * across * dot(n, up) - dot(VIEW, up);
	float mirror = smoothstep(-0.3, 0.7, mirrored);
	vec3 shine = mix(metal_ground, metal_sky, mirror) * metal_shine * orm.b;
	float edge = 1.0 - clamp(across, 0.0, 1.0);
	edge *= edge;
	float smoothness = 1.0 - orm.g;
	// Cubed, so it stays on plastic: on the cape and on leather it would look like dust.
	float gleam = smoothness * smoothness * smoothness * (0.4 + 0.6 * mirror) * (1.0 - orm.b);
	ALBEDO = mix(tint, flash_color, look.x);
	METALLIC = orm.b * metal_dark;
	ROUGHNESS = max(orm.g, 0.08);
	SPECULAR = 0.25;
	AO = occlusion;
	AO_LIGHT_AFFECT = 0.4;
	EMISSION = ALBEDO * (fill * sky + shine) * occlusion + flash_color * look.x * 0.8;
	// Both are display values, so they add up as squares.
	vec3 haze = rim_color * (sheen + rim * edge * edge) * gleam * occlusion * look.y * look.z;
	EMISSION = sqrt(EMISSION * EMISSION + haze * haze);
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float lit = clamp((facing + wrap) / (1.0 + wrap), 0.0, 1.0);
	float front = (1.0 - lit) * max(dot(NORMAL, VIEW), 0.0) * lamp;
	DIFFUSE_LIGHT += (lit * sun + front) * ATTENUATION * LIGHT_COLOR / PI;
	// One soft lobe: broad and faint on cloth, tighter and brighter on the helmet and on metal,
	// whose highlight takes its colour. Pale surfaces get less, so white never burns out.
	float smoothness = 1.0 - ROUGHNESS;
	float power = mix(5.0, 90.0, smoothness * smoothness);
	float spot = pow(max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0), power);
	spot += (1.0 - lit) * lamp * pow(max(dot(NORMAL, LAMP_HALF), 0.0), power);
	float metal = clamp(METALLIC / metal_dark, 0.0, 1.0);
	vec3 colour = mix(vec3(1.0 - 0.7 * dot(ALBEDO, vec3(0.3, 0.6, 0.1))), ALBEDO, metal);
	SPECULAR_LIGHT += (
		spot * smoothness * smoothness * smoothness * gloss * look.z * colour * ATTENUATION * LIGHT_COLOR / PI
	);
}
