shader_type canvas_item;
render_mode unshaded;

// Blood loss dims the edges first, eyelids close from top and bottom.
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float lids : hint_range(0.0, 1.0) = 0.0;
uniform float black : hint_range(0.0, 1.0) = 0.0;
uniform float tint : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 center = UV - vec2(0.5);
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float radius = length(center * vec2(aspect, 1.0)) / max(0.5 * aspect, 0.5);
	float edge = smoothstep(mix(0.95, 0.15, darkness), 1.05, radius * 1.1);
	float dim = darkness * (0.42 + 0.58 * edge);
	float open_half = 0.5 * (1.0 - lids) * (1.0 - 0.28 * clamp(center.x * center.x * 4.0, 0.0, 1.0) * lids);
	float lid = lids > 0.001 ? smoothstep(open_half - 0.035, open_half + 0.004, abs(center.y)) : 0.0;
	float covered = clamp(max(max(dim, lid), black), 0.0, 1.0);
	float red = tint * mix(0.45, 1.0, smoothstep(0.14, 0.93, radius)) * (1.0 - covered);
	float opacity = covered + red;
	COLOR = vec4(vec3(0.42, 0.035, 0.045) * red / max(opacity, 0.001), opacity);
}
