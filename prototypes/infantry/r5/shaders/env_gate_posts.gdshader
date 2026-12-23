// The island lane's gate posts: baked vertex colours like env_bot.gdshader. The mesh was baked with
// a green lamp on the left and a red one on the right; whichever gate stands there, its outer post
// shows the gate's own colour. The middle post belongs to both and stays warm white.
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec3 lamp_left : source_color = vec3(0.55, 1.0, 0.65);
uniform vec3 lamp_right : source_color = vec3(1.0, 0.62, 0.56);

varying vec3 tint;

void vertex() {
	// Only the lamps are that bright; steel ends at 0.7.
	bool lamp = max(COLOR.r, max(COLOR.g, COLOR.b)) > 0.85 && abs(VERTEX.x) > 1.0;
	tint = lamp ? (VERTEX.x < 0.0 ? lamp_left : lamp_right) : COLOR.rgb;
}

void fragment() {
	ALBEDO = tint;
}
