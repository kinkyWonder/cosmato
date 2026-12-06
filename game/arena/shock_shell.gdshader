shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

uniform vec3 wave_color : source_color = vec3(1.0, 0.72, 0.45);
uniform float opacity : hint_range(0.0, 1.0) = 0.72;

varying vec3 shell_position;

void vertex() {
	shell_position = VERTEX;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, 3.0);
	float low_edge = 1.0 - smoothstep(0.04, 0.48, abs(shell_position.y));
	float ripples = 0.87 + 0.13 * sin(shell_position.y * 29.0 + shell_position.x * 14.0);
	ALBEDO = wave_color * (0.65 + rim * 1.6);
	ALPHA = opacity * (0.026 + rim * 0.46 + rim * low_edge * 0.24) * ripples;
}
