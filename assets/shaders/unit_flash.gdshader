// Battle units drawn by MultiMesh. INSTANCE_CUSTOM.r is the hit flash (0..1) written by
// view/entity_renderer.gd; the unit turns white while it is 1.
shader_type spatial;

uniform vec4 albedo : source_color = vec4(1.0);
uniform bool unshaded = false;

varying float flash;

void vertex() {
	flash = INSTANCE_CUSTOM.r;
}

void fragment() {
	ALBEDO = mix(albedo.rgb, vec3(1.0), flash);
	EMISSION = albedo.rgb * (unshaded ? 1.0 : 0.0) + vec3(flash * 0.8);
}
