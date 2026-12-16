// Spike cones of a trap (view/hazards/hazard_slot.gd): bright steel shafts with red tips, so a
// raised trap reads as dangerous from the far end of the lane.
shader_type spatial;

uniform vec3 steel : source_color = vec3(0.82, 0.84, 0.9);
uniform vec3 tip : source_color = vec3(1.0, 0.12, 0.08);
// The cone mesh's height; VERTEX.y runs from -height / 2 to height / 2.
uniform float height = 0.5;

varying float up;

void vertex() {
	up = VERTEX.y / height + 0.5;
}

void fragment() {
	float red = smoothstep(0.55, 0.8, up);
	ALBEDO = mix(steel, tip, red);
	METALLIC = 0.6 * (1.0 - red);
	ROUGHNESS = 0.35;
	EMISSION = tip * red * 0.7;
}
