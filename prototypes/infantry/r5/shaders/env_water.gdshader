// The sea of the island lane. One big quad; the shallows and foam come from a small map of how deep
// the water is beside the land (it scrolls with the land), the movement from one tiling noise read
// twice. No screen or depth texture, no light: a few additions per pixel on a phone.
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform sampler2D shore : repeat_enable, filter_linear;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform float offset = 0.0;
uniform float clock = 0.0;
uniform float seg_length = 43.2;
uniform float shore_half = 24.0;
uniform vec3 foam_color : source_color = vec3(0.93, 1.0, 0.99);
uniform vec3 shallow : source_color = vec3(0.42, 0.95, 0.93);
uniform vec3 lagoon : source_color = vec3(0.17, 0.85, 0.945);
uniform vec3 open_sea : source_color = vec3(0.125, 0.715, 0.94);
uniform vec3 horizon : source_color = vec3(0.522, 0.757, 0.925);

varying vec2 at;
varying vec3 look;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	at = vec2(world.x, world.z - offset);
	look = world - CAMERA_POSITION_WORLD;
}

void fragment() {
	// The map holds x across and one length of land down, row 0 at z = 0; it stops at its edges.
	vec2 uv = vec2(clamp(at.x / shore_half * 0.5 + 0.5, 0.01, 0.99), -at.y / seg_length);
	float depth = texture(shore, uv).r;
	// Noise tiles are whole fractions of the segment, so scrolling round never jumps.
	vec2 tile = at / vec2(10.8, 14.4);
	float swell = texture(noise, tile + vec2(clock * 0.012, clock * 0.020)).r;
	float ripple = texture(noise, tile * 2.0 + vec2(-clock * 0.018, clock * 0.026) + swell * 0.10).g;
	vec3 colour = mix(shallow, lagoon, smoothstep(0.05, 0.38, depth));
	colour = mix(colour, open_sea, smoothstep(0.30, 1.0, depth));
	float low = clamp(-look.y / length(look), 0.0, 1.0);
	float away = max(pow(1.0 - low, 6.0), smoothstep(70.0, 190.0, length(look)));
	// Light and dark ripples close by; far away they would only flicker.
	float near = 1.0 - smoothstep(0.35, 0.85, away);
	colour *= 1.0 + ((swell - 0.5) * 0.07 + (ripple - 0.5) * 0.10) * near;
	colour += vec3(0.22, 0.24, 0.22) * smoothstep(0.78, 0.98, ripple) * near * 0.35;
	colour = mix(colour, horizon, away);
	float edge = 0.075 + 0.080 * swell + 0.030 * sin(clock * 1.1 + at.y * 0.8727);
	colour = mix(colour, foam_color, (1.0 - smoothstep(edge, edge + 0.05, depth)) * (1.0 - 0.5 * away));
	ALBEDO = colour;
}
