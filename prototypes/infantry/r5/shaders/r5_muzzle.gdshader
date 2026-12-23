// A muzzle flash that glows (P4-A6.0-R5-3): crossed quads with a soft flame, brightest at the
// gun's mouth. UV.y runs from the mouth (0) to the tip (1); the instance colour's alpha fades it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 core : source_color = vec3(1.0, 0.95, 0.72);
uniform vec3 edge : source_color = vec3(1.0, 0.45, 0.06);

void fragment() {
	float side = abs(UV.x * 2.0 - 1.0);
	// Narrow at the mouth, widest a third of the way, pointed at the tip.
	float wide = sqrt(UV.y + 0.04) * (1.0 - UV.y) * 2.2;
	float flame = 1.0 - smoothstep(0.0, wide, side);
	flame *= 1.0 - smoothstep(0.55, 1.0, UV.y);
	ALBEDO = mix(edge, core, flame * flame);
	ALPHA = flame * COLOR.a;
}
