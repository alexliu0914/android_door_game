// The R2 infantry of the second art round (P4-A6.0-R2), drawn by MultiMesh. Included by
// infantry_r2.gdshader (the game's own lighting) and infantry_r2_soft.gdshader (SOFT_LIGHT: a
// wrapped sun, a sky fill and an optional helmet highlight).
// INSTANCE_CUSTOM is R1's: r hit flash, g step phase in cycles, b run amount, a recoil 1..0.
// Per vertex: COLOR its colour; UV.x its part (0 torso, 1 left leg, 2 right leg, 3 arms and
// rifle, 4 head and helmet, 5 backpack); UV.y how far along the part it is (legs: hip to foot,
// arms: shoulder to hand, torso: waist to shoulder); UV2.x ambient occlusion, plus 2 on glossy
// surfaces; UV2.y how far below the knee it is. Joint heights are uniforms, read from
// infantry_stats.json, so they scale with nothing: the instance transform scales the result.

uniform vec3 flash_color : source_color = vec3(1.0);
uniform bool animate = true;
// 0 carries the rifle across the chest, 1 aims it forward. The mesh is built aiming.
uniform float aim = 1.0;
uniform float waist_y = 0.25;
uniform float hip_y = 0.255;
uniform float knee_y = 0.165;
uniform float shoulder_y = 0.435;
uniform float neck_y = 0.48;
// (x, z) the arms and rifle turn about between the two poses.
uniform vec2 carry_pivot = vec2(0.0, -0.13);
uniform float ao_strength = 0.0;
uniform float gloss_strength = 0.0;
#ifdef SOFT_LIGHT
// How far the sun reaches round to the shaded side, 0 being plain Lambert.
uniform float wrap = 0.55;
// Light from the sky and, a little less, the ground, as a share of the surface colour.
uniform float fill = 0.26;
// Share of the sun kept. Under the game's light a white surface facing the sun gets about 1.4
// times its colour (sun 1.0 + ambient 0.39) and clips; the fill replaces what this takes away, so
// sunlit surfaces land near their palette colour and shaded ones come up.
uniform float sun = 0.45;
#endif

const float LEG_SWING = 0.62;
const float KNEE_REST = 0.12;
const float KNEE_BEND = 1.05;
const float IDLE_BOB = 0.005;
const float RUN_LEAN = 0.16;
const float TWIST = 0.2;
const float PACK_BOUNCE = 0.012;
const float RECOIL_SLIDE = 0.05;
const float RECOIL_SHOULDER = 0.02;
const float RECOIL_PITCH = 0.14;
const float RECOIL_LEAN = 0.05;
const float CARRY_YAW = 0.95;
const float CARRY_LIFT = 0.035;
const float CARRY_BACK = 0.045;
const float ARM_PUMP = 0.012;

varying float flash;
varying vec3 tint;
varying float shine;
varying float sky;

// See infantry_proto.gdshader: the compatibility renderer linearises vertex colours once more.
vec3 undo_linearise(vec3 c) {
	vec3 low = c * 12.92;
	vec3 high = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
	return mix(high, low, lessThan(c, vec3(0.0031308)));
}

// Turns (y, z) about the x axis; a positive angle swings a point below the joint forward (-z).
vec2 pitch(vec2 yz, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(yz.x * c - yz.y * s, yz.x * s + yz.y * c);
}

// Turns (x, z) about the vertical; a positive angle swings a point in front (-z) to the left.
vec2 yaw(vec2 xz, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(xz.x * c + xz.y * s, -xz.x * s + xz.y * c);
}

void vertex() {
	flash = INSTANCE_CUSTOM.r;
	float gloss = step(1.5, UV2.x);
	float ao = UV2.x - 2.0 * gloss;
	tint = undo_linearise(COLOR.rgb) * mix(1.0, ao, ao_strength);
	shine = gloss * gloss_strength;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (animate) {
		float phase = INSTANCE_CUSTOM.g * TAU;
		float run = INSTANCE_CUSTOM.b;
		float kick = INSTANCE_CUSTOM.a * aim;
		float carry = 1.0 - aim;
		int part = int(UV.x + 0.5);
		float along = UV.y;
		float step_wave = sin(phase);
		float stride = step_wave * LEG_SWING * run;
		// Both legs are equally far from upright, so lowering the body by what a turned leg
		// loses in height keeps the standing foot on the ground. This is the run's bob.
		float drop = hip_y * (1.0 - cos(stride));
		float breath = sin(phase) * IDLE_BOB * (1.0 - run);
		float lean = -RUN_LEAN * run + RECOIL_LEAN * kick;
		float twist = step_wave * TWIST * run;
		if (part == 1 || part == 2) {
			float side = part == 1 ? 1.0 : -1.0;
			// The knee folds while its leg comes forward and straightens for the landing.
			float bend = (KNEE_REST + KNEE_BEND * max(side * cos(phase), 0.0)) * run * UV2.y;
			vec2 knee = vec2(knee_y, 0.0);
			v.yz = knee + pitch(v.yz - knee, -bend);
			n.yz = pitch(n.yz, -bend);
			vec2 hip = vec2(hip_y, 0.0);
			v.yz = hip + pitch(v.yz - hip, side * stride);
			n.yz = pitch(n.yz, side * stride);
			// The hips turn against the shoulders.
			v.xz = yaw(v.xz, -twist * 0.4 * (1.0 - along));
			v.y = max(v.y - drop, 0.0);
		} else {
			vec2 waist = vec2(waist_y, 0.0);
			float turn = twist;
			if (part == 0) {
				turn = twist * along;
				v.y += breath * along;
				v.z += RECOIL_SHOULDER * kick * along;
			} else if (part == 5) {
				// The pack lands a moment after the body does.
				v.y += breath - PACK_BOUNCE * cos(2.0 * phase - 0.9) * run;
			} else if (part == 3) {
				float swing = CARRY_YAW * carry * along;
				v.xz = carry_pivot + yaw(v.xz - carry_pivot, swing);
				n.xz = yaw(n.xz, swing);
				v.y += (CARRY_LIFT * carry + ARM_PUMP * sin(2.0 * phase) * run * carry) * along;
				v.z += CARRY_BACK * carry * along;
				vec2 shoulder = vec2(shoulder_y, 0.0);
				float rise = RECOIL_PITCH * kick * along;
				v.yz = shoulder + pitch(v.yz - shoulder, rise);
				n.yz = pitch(n.yz, rise);
				v.z += mix(RECOIL_SHOULDER, RECOIL_SLIDE, along) * kick;
				v.y += breath;
			} else {
				// The head stays level while the body leans, and turns less than the shoulders.
				vec2 neck = vec2(neck_y, 0.0);
				v.yz = neck + pitch(v.yz - neck, -lean * 0.7);
				n.yz = pitch(n.yz, -lean * 0.7);
				turn = twist * 0.35;
				v.y += breath;
				v.z += RECOIL_SHOULDER * kick;
			}
			v.xz = yaw(v.xz, turn);
			n.xz = yaw(n.xz, turn);
			v.yz = waist + pitch(v.yz - waist, lean);
			n.yz = pitch(n.yz, lean);
			v.y -= drop;
		}
		VERTEX = v;
		NORMAL = n;
	}
	sky = n.y * 0.5 + 0.5;
}

void fragment() {
	ALBEDO = mix(tint, flash_color, flash);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	EMISSION = flash_color * flash * 0.8;
#ifdef SOFT_LIGHT
	EMISSION += ALBEDO * fill * mix(0.8, 1.0, sky);
#endif
}

#ifdef SOFT_LIGHT
void light() {
	float facing = dot(NORMAL, LIGHT);
	float lit = clamp((facing + wrap) / (1.0 + wrap), 0.0, 1.0);
	DIFFUSE_LIGHT += lit * sun * ATTENUATION * LIGHT_COLOR / PI;
	// A small, soft highlight on the helmet only: the rest stays matt.
	vec3 half_way = normalize(LIGHT + VIEW);
	float spot = pow(max(dot(NORMAL, half_way), 0.0), 36.0);
	SPECULAR_LIGHT += spot * shine * 0.35 * ATTENUATION * LIGHT_COLOR / PI;
}
#endif
