// The island lane's bullets: a bright head and a tail that fades out, one MultiMesh. UV.y runs from
// the head (0) to the end of the tail (1). INSTANCE_CUSTOM.gba is the colour of the weapon tier.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float opacity : hint_range(0.0, 1.0) = 0.85;
uniform vec3 core : source_color = vec3(1.0, 0.95, 0.62);

varying vec3 tint;

void vertex() {
	tint = INSTANCE_CUSTOM.gba;
}

void fragment() {
	float head = 1.0 - smoothstep(0.10, 0.34, UV.y);
	ALBEDO = mix(tint, core, head * 0.8);
	ALPHA = opacity * mix(1.0 - smoothstep(0.25, 1.0, UV.y), 1.0, head);
}
