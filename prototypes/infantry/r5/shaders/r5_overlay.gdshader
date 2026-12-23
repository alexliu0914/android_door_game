// Debug marks on the ground (P4-A6.0-R5-3): the real soldiers' collision circles and the places
// of the drawn figures. Drawn over everything, so they show through the soldiers.
//   INSTANCE_CUSTOM.r  0 a real soldier: a ring with a dot; 1 a drawn figure: a small diamond
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled;

uniform vec3 real_color : source_color = vec3(1.0, 0.45, 0.05);
uniform vec3 drawn_color : source_color = vec3(0.1, 0.85, 1.0);

varying flat float kind;

void vertex() {
	kind = INSTANCE_CUSTOM.r;
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float away = length(at);
	float soft = fwidth(away) + 0.02;
	float ring = smoothstep(1.0, 1.0 - soft, away) * smoothstep(0.84 - soft, 0.84, away);
	float dot_real = smoothstep(0.24, 0.24 - soft, away);
	float diamond = abs(at.x) + abs(at.y);
	ALBEDO = kind < 0.5 ? real_color : drawn_color;
	ALPHA = kind < 0.5 ? max(ring * 0.75, dot_real) : smoothstep(1.0, 1.0 - soft, diamond) * 0.95;
}
