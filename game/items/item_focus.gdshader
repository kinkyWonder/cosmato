shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.60, 0.98, 0.86);

void fragment() {
	float rim = pow(1.0 - max(0.0, dot(normalize(NORMAL), normalize(VIEW))), 1.65);
	ALBEDO = tint;
	ALPHA = 0.16 + 0.74 * rim;
}
