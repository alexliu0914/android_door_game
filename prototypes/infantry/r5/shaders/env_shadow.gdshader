// Soft contact shadows: one dark oval per soldier, robot or post, all in one MultiMesh.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform float strength = 0.42;
uniform vec3 tint : source_color = vec3(0.07, 0.09, 0.16);

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float soft = 1.0 - smoothstep(0.15, 1.0, d);
	ALBEDO = tint;
	ALPHA = strength * soft;
}
