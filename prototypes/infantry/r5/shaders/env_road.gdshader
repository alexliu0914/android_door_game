// The island lane's road: slabs, painted lines and the walls' soft shadow, all worked out from the
// position, so it needs no texture and stays sharp close to the camera. `offset` moves the pattern
// with the land; the pattern repeats every 14.4 m (two slab rows x 7, four dashes).
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform float offset = 0.0;
uniform vec3 slab : source_color = vec3(0.394, 0.422, 0.500);
uniform vec3 joint : source_color = vec3(0.300, 0.322, 0.388);
uniform vec3 paint : source_color = vec3(0.965, 0.965, 0.935);
uniform vec3 edge_paint : source_color = vec3(0.925, 0.912, 0.880);
uniform vec3 haze : source_color = vec3(0.62, 0.82, 0.93);

const float PERIOD = 14.4;
const vec2 SLAB = vec2(1.5, 14.4 / 14.0);
const float DASH = 3.6;

varying vec2 at;
varying float far;

void vertex() {
	at = vec2(VERTEX.x, VERTEX.z - offset);
	far = distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD);
}

// Coverage of a line of half width w at distance d from its middle, for a pixel p metres wide.
float line(float d, float w, float p) {
	return clamp((w - d) / p + 0.5, 0.0, 1.0) * min(2.0 * w / p, 1.0);
}

void fragment() {
	vec2 p = max(fwidth(at), vec2(1e-4));
	float z = mod(at.y, PERIOD);
	float row = floor(z / SLAB.y);
	vec2 cell = vec2(at.x / SLAB.x + 0.5 * mod(row, 2.0), z / SLAB.y);
	vec2 inside = (0.5 - abs(fract(cell) - 0.5)) * SLAB;
	float gap = max(line(inside.x, 0.013, p.x), line(inside.y, 0.013, p.y));
	float shade = fract(sin(dot(vec2(floor(cell.x), row), vec2(12.99, 78.23))) * 437.58);
	// Each slab a little different up close; far away the differences would only flicker.
	vec3 colour = slab * (1.0 + (shade - 0.5) * 0.10 * (1.0 - smoothstep(25.0, 60.0, far)));
	colour = mix(colour, joint, gap * 0.85);
	float dash = abs(fract(z / DASH) * DASH - 0.85);
	colour = mix(colour, paint, line(abs(at.x), 0.09, p.x) * line(dash, 0.85, p.y));
	colour = mix(colour, edge_paint, line(abs(abs(at.x) - 4.27), 0.055, p.x));
	// The sun stands on the right: the right wall throws a shadow, the left one only darkens its foot.
	float right = 1.0 - smoothstep(4.10, 4.52, at.x);
	float left = smoothstep(-4.56, -4.34, at.x);
	colour *= mix(0.62, 1.0, right) * mix(0.72, 1.0, left);
	ALBEDO = mix(colour, haze, 0.16 * smoothstep(60.0, 150.0, far));
}
