// A gate: a translucent standing panel with a bright edge, and for growth gates a progress bar
// along the bottom. Everything is drawn here so one quad per gate is enough (no extra nodes).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 tint : source_color = vec4(0.2, 0.5, 1.0, 0.4);
uniform vec4 edge_color : source_color = vec4(0.7, 0.9, 1.0, 1.0);
uniform vec4 bar_color : source_color = vec4(1.0, 0.85, 0.25, 1.0);
// Panel size in metres, so the edge and the bar keep their thickness whatever the width.
uniform vec2 size = vec2(3.0, 2.2);
uniform float border = 0.07;
// < 0 hides the bar.
uniform float progress = -1.0;
// 0..1 pulse from a growth step or a hit; brightens the panel.
uniform float glow = 0.0;

void fragment() {
	vec2 p = vec2(UV.x * size.x, (1.0 - UV.y) * size.y);
	float edge_dist = min(min(p.x, size.x - p.x), min(p.y, size.y - p.y));
	float edge = 1.0 - step(border, edge_dist);
	vec3 colour = mix(tint.rgb, edge_color.rgb, edge);
	// More opaque near the floor, so the panel reads as a wall rather than a flat sticker.
	float alpha = tint.a * (0.6 + 0.4 * (1.0 - UV.y));
	alpha = mix(alpha, 1.0, edge * 0.9);
	if (progress >= 0.0) {
		float bar_h = 0.22;
		float margin = 0.3;
		float in_bar = step(0.2, p.y) * step(p.y, 0.2 + bar_h) * step(margin, p.x) * step(p.x, size.x - margin);
		float fill = step((p.x - margin) / (size.x - 2.0 * margin), progress);
		vec3 bar = mix(vec3(0.05, 0.07, 0.12), bar_color.rgb, fill);
		colour = mix(colour, bar, in_bar);
		alpha = mix(alpha, 0.95, in_bar);
	}
	ALBEDO = mix(colour, vec3(1.0), glow * 0.6);
	ALPHA = clamp(alpha + glow * 0.3, 0.0, 1.0);
}
