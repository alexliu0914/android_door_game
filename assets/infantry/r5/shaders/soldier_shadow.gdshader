// A soft dark oval under each soldier (P4-A6.0, D34), one MultiMesh quad per soldier. No depth write
// and no lighting, so 300 of them cost one draw call and a little blending.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform float strength = 0.38;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = vec3(0.0);
	ALPHA = strength * (1.0 - smoothstep(0.35, 1.0, d));
}
