// Battle units drawn by MultiMesh. INSTANCE_CUSTOM.r is the hit flash (0..1) written by
// view/entity_renderer.gd; the unit turns white while it is 1. With custom_tint, INSTANCE_CUSTOM.gba
// is the instance's colour (bullet looks by weapon tier) instead of albedo. With vertex_shade the mesh's
// UV.x (1 = unchanged) darkens parts of it (the soldier's gun barrel, P4-A3); vertex COLOR is not
// used because a MultiMesh without instance colours does not pass it through.
shader_type spatial;

uniform vec4 albedo : source_color = vec4(1.0);
uniform bool unshaded = false;
uniform bool custom_tint = false;
uniform bool vertex_shade = false;
// What the unit turns while flash is 1; white for a hit, red for a gate that costs soldiers.
uniform vec3 flash_color : source_color = vec3(1.0);

varying float flash;
varying vec3 tint;

void vertex() {
	flash = INSTANCE_CUSTOM.r;
	tint = custom_tint ? INSTANCE_CUSTOM.gba : albedo.rgb;
	if (vertex_shade) {
		tint *= UV.x;
	}
}

void fragment() {
	ALBEDO = mix(tint, flash_color, flash);
	EMISSION = tint * (unshaded ? 1.0 : 0.0) + flash_color * flash * 0.8;
}
