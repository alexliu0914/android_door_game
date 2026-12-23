// The island lane's number gate: a glowing translucent wall with a bright frame (the approved
// picture's _glow_panel). One quad draws both
// sides; the gap between them is left clear for the middle post.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint_left : source_color = vec3(0.05, 0.72, 0.28);
uniform vec3 edge_left : source_color = vec3(0.55, 1.0, 0.65);
uniform vec3 tint_right : source_color = vec3(0.90, 0.10, 0.10);
uniform vec3 edge_right : source_color = vec3(1.0, 0.62, 0.56);
// The whole quad, and the clear gap in its middle, in metres.
uniform vec2 size = vec2(8.44, 2.7);
uniform float gap = 0.28;
uniform float opacity = 0.62;
uniform float border = 0.06;

void fragment() {
	vec2 p = UV * size;
	bool right = UV.x > 0.5;
	float side = abs(p.x - size.x * 0.5) - gap * 0.5;
	float d = min(min(side, min(p.x, size.x - p.x)), min(p.y, size.y - p.y));
	float line = 1.0 - smoothstep(border - 0.01, border + 0.02, d);
	float halo = pow(max(1.0 - max(d, 0.0) / 0.55, 0.0), 2.0);
	// Denser near the ground, so it reads as a wall and not as a sticker.
	float body = opacity * (0.7 + 0.4 * UV.y);
	ALBEDO = mix(right ? tint_right : tint_left, right ? edge_right : edge_left, max(line, halo * 0.45));
	ALPHA = clamp(body + halo * 0.35 + line * 0.9, 0.0, 1.0) * step(0.0, side);
}
