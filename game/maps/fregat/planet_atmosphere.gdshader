shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

// Soft rim glow around the planet seen through the windows.
uniform vec3 tint : source_color = vec3(0.45, 0.65, 1.0);
uniform float power = 3.0;
uniform float strength = 1.2;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), power);
	ALBEDO = tint * rim * strength;
}
