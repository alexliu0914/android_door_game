// The island lane's red robots: baked vertex colours like env_scenery.gdshader, plus
// a hit flash. In a MultiMesh the flash is INSTANCE_CUSTOM.r (its instance colours must be white,
// or COLOR holds garbage); a single mesh uses the uniform.
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_color : source_color = vec3(1.0);
// A colour laid over the body (alpha: how much), for the boss's wind-ups.
uniform vec4 shade : source_color = vec4(0.85, 0.12, 0.1, 0.0);
uniform bool instanced = false;

varying vec3 tint;

void vertex() {
	// Red carries the baked light on these bodies; without it a strong colour would flatten them.
	tint = mix(COLOR.rgb, shade.rgb * (0.5 + 0.6 * COLOR.r), shade.a);
	tint = mix(tint, flash_color, instanced ? INSTANCE_CUSTOM.r : flash);
}

void fragment() {
	ALBEDO = tint;
}
