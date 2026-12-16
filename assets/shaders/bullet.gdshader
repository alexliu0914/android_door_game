// Bullets drawn by one MultiMesh (view/entity_renderer.gd). Translucent and unshaded so a dense
// volley reads as streaks with the enemies, gates and boss showing through, not as a solid sheet.
// INSTANCE_CUSTOM.gba is the instance's colour (the weapon tier's look).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float opacity : hint_range(0.0, 1.0) = 0.6;

varying vec3 tint;

void vertex() {
	tint = INSTANCE_CUSTOM.gba;
}

void fragment() {
	ALBEDO = tint;
	ALPHA = opacity;
}
