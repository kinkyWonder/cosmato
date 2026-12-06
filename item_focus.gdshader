shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.48, 0.77, 0.70);

void fragment() {
	float rim = pow(1.0 - max(0.0, dot(normalize(NORMAL), normalize(VIEW))), 2.4);
	ALBEDO = tint;
	ALPHA = 0.09 + 0.58 * rim;
}
