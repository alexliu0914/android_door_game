// The island lane's red robots and gate posts: baked vertex colours like env_scenery.gdshader, plus
// a hit flash. In a MultiMesh the flash is INSTANCE_CUSTOM.r (its instance colours must be white,
// or COLOR holds garbage); a single mesh uses the uniform.
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_color : source_color = vec3(1.0);
// How far the body reddens and darkens, for the boss's wind-ups.
uniform vec4 shade : source_color = vec4(0.85, 0.12, 0.1, 0.0);
uniform bool instanced = false;

varying vec3 tint;

void vertex() {
	tint = mix(COLOR.rgb, shade.rgb, shade.a);
	tint = mix(tint, flash_color, instanced ? INSTANCE_CUSTOM.r : flash);
}

void fragment() {
	ALBEDO = tint;
}
