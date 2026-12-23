// The island lane's sky behind everything: a gradient, the approved clouds from one small strip and,
// under the horizon, the colour of the far sea, so the water's far edge never shows. One full screen
// quad at the far plane; the scenery in front of it hides most of it before it costs anything.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform vec3 at_horizon : source_color = vec3(0.765, 0.885, 0.935);
uniform vec3 above : source_color = vec3(0.575, 0.810, 0.930);
uniform vec3 high : source_color = vec3(0.310, 0.640, 0.900);
uniform vec3 sea : source_color = vec3(0.522, 0.757, 0.925);
// The strip: width, lowest and highest point in metres, and how far away it hangs.
uniform vec4 strip = vec4(423.0, 14.0, 84.0, 342.0);
uniform float drift = 0.0;

varying vec3 direction;

void vertex() {
	vec3 view = vec3(VERTEX.xy / vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]), -1.0);
	direction = mat3(INV_VIEW_MATRIX) * view;
	POSITION = vec4(VERTEX.xy, -0.99999, 1.0);
}

void fragment() {
	vec3 d = normalize(direction);
	vec3 colour = mix(at_horizon, above, smoothstep(0.0, 0.13, d.y));
	colour = mix(colour, high, smoothstep(0.12, 0.55, d.y));
	// The army never turns the camera round, so a flat strip ahead is enough.
	vec2 p = direction.xy / max(-direction.z, 0.05) * strip.w;
	vec2 uv = vec2((p.x + drift) / strip.x + 0.5, 1.0 - (p.y + 12.0 - strip.y) / (strip.z - strip.y));
	vec4 cloud = texture(clouds, uv);
	float inside = step(0.0, uv.y) * step(uv.y, 1.0);
	// To the side of the strip and down at the horizon its clouds are squeezed into thin upright
	// streaks: a camera close to the ground, or one turned sideways, sees no clouds there.
	float seen = smoothstep(0.55, 0.8, -d.z) * smoothstep(0.012, 0.045, d.y);
	colour = mix(colour, cloud.rgb, cloud.a * inside * seen);
	ALBEDO = mix(sea, colour, smoothstep(-0.0015, 0.0015, d.y));
}
