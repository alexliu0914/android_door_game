// The P4-A6.0 infantry prototype, drawn by MultiMesh (infantry_renderer.gd). INSTANCE_CUSTOM:
//   r  hit flash, 0..1 (as in unit_flash.gdshader)
//   g  step phase in cycles; one cycle is a left and a right step
//   b  run amount, 0 standing .. 1 running
//   a  recoil, 1 at the shot and falling to 0
// The mesh says how each vertex moves: COLOR is its colour, UV.x its part (0 torso and backpack,
// 1 left leg, 2 right leg, 3 arms and rifle, 4 head and helmet), UV.y how far along the part it
// is (0 at the joint, 1 at the end) and UV2 the (y, z) of the part's joint. Each part turns as one
// rigid group about its joint, so the hands stay on the rifle and the backpack on the back.
shader_type spatial;

uniform vec3 flash_color : source_color = vec3(1.0);
// Height the upper body leans about. tools/art/build_infantry.py writes it to infantry_stats.json.
uniform float waist_y = 0.27;
uniform bool animate = true;

const float LEG_SWING = 0.7;
const float FOOT_LIFT = 0.05;
const float RUN_BOB = 0.028;
const float IDLE_BOB = 0.005;
const float RUN_LEAN = 0.13;
const float TWIST = 0.2;
const float RECOIL_SLIDE = 0.05;
const float RECOIL_PITCH = 0.2;
const float RECOIL_LEAN = 0.05;

varying float flash;
varying vec3 tint;

// The GLB stores linear colours, as glTF requires, but the compatibility renderer treats vertex
// colours as sRGB and linearises them once more, which came out far too dark and saturated
// (helmet #2463E8 measured as #001DCD on screen). Encoding them first cancels that step.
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

// Turns (x, z) about the vertical.
vec2 yaw(vec2 xz, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(xz.x * c + xz.y * s, -xz.x * s + xz.y * c);
}

void vertex() {
	flash = INSTANCE_CUSTOM.r;
	tint = undo_linearise(COLOR.rgb);
	if (animate) {
		float phase = INSTANCE_CUSTOM.g * TAU;
		float run = INSTANCE_CUSTOM.b;
		float kick = INSTANCE_CUSTOM.a;
		int part = int(UV.x + 0.5);
		float along = UV.y;
		vec2 joint = UV2;
		float step_wave = sin(phase);
		// The body is highest in mid-stride, twice per cycle.
		float bob = (0.5 - 0.5 * cos(2.0 * phase)) * RUN_BOB * run;
		float breath = sin(phase) * IDLE_BOB * (1.0 - run);
		float lean = -RUN_LEAN * run + RECOIL_LEAN * kick;
		vec3 v = VERTEX;
		vec3 n = NORMAL;
		if (part == 1 || part == 2) {
			float side = part == 1 ? 1.0 : -1.0;
			float swing = side * step_wave * LEG_SWING * run;
			v.yz = joint + pitch(v.yz - joint, swing);
			n.yz = pitch(n.yz, swing);
			// The leg coming forward lifts its foot; the other one stays on the ground.
			v.y += max(side * cos(phase), 0.0) * FOOT_LIFT * run * along;
			// The hips turn against the shoulders.
			v.xz = yaw(v.xz, -step_wave * TWIST * 0.4 * run * (1.0 - along));
			v.y = max(v.y + bob * (1.0 - along), 0.0);
		} else {
			vec2 waist = vec2(waist_y, 0.0);
			float turn = 0.0;
			if (part == 0) {
				turn = step_wave * TWIST * run * along;
				v.y += breath * along;
			} else if (part == 3) {
				turn = step_wave * TWIST * 0.5 * run;
				float rise = RECOIL_PITCH * kick;
				v.yz = joint + pitch(v.yz - joint, rise);
				n.yz = pitch(n.yz, rise);
				v.z += RECOIL_SLIDE * kick;
				v.y += breath;
			} else {
				// The head stays level while the body leans.
				v.yz = joint + pitch(v.yz - joint, -lean * 0.7);
				n.yz = pitch(n.yz, -lean * 0.7);
				v.y += breath;
			}
			v.xz = yaw(v.xz, turn);
			n.xz = yaw(n.xz, turn);
			v.yz = waist + pitch(v.yz - waist, lean);
			n.yz = pitch(n.yz, lean);
			v.y += bob;
		}
		VERTEX = v;
		NORMAL = n;
	}
}

void fragment() {
	ALBEDO = mix(tint, flash_color, flash);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	EMISSION = flash_color * flash * 0.8;
}
