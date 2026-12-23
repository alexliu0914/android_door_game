// The island lane's baked scenery (P4-A6.0-R5-3): light, soft shadow and occlusion are already in
// the vertex colours (tools/art/r5/game/island.py), so nothing is lit here. The colours are
// display colours, which is what the Compatibility renderer works in. Alpha says how firmly a vertex
// stands: 1 does not move, 0 sways fully (palm crowns).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float clock = 0.0;
uniform vec3 haze : source_color = vec3(0.62, 0.82, 0.93);
// Haze starts at x metres from the camera and reaches y (its largest share) at z.
uniform vec3 haze_range = vec3(60.0, 0.14, 170.0);

varying vec3 tint;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float loose = 1.0 - COLOR.a;
	// Whole turns per length of land, so the sway does not jump at a seam.
	float phase = VERTEX.z * 0.8727 + VERTEX.x;
	VERTEX.x += loose * 0.16 * sin(clock * 1.7 + phase);
	VERTEX.y += loose * 0.07 * sin(clock * 2.9 + phase * 2.0);
	float far = distance(world, CAMERA_POSITION_WORLD);
	tint = mix(COLOR.rgb, haze, haze_range.y * smoothstep(haze_range.x, haze_range.z, far));
}

void fragment() {
	ALBEDO = tint;
}
