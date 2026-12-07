shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform sampler2D scene_view : filter_linear, repeat_disable;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float radius = length(p);
	float edge = max(fwidth(radius), 0.007);
	float circle = 1.0 - smoothstep(1.0 - edge, 1.0, radius);
	vec3 scene = texture(scene_view, UV).rgb;
	float shading = mix(1.0, 0.45, smoothstep(0.58, 0.99, radius));
	vec3 glass = scene * vec3(0.94, 0.99, 1.0) * shading;
	float inner = 1.0 - smoothstep(0.89, 0.96, radius);
	vec3 rim = mix(vec3(0.035, 0.042, 0.045), vec3(0.13, 0.14, 0.15),
		smoothstep(0.96, 0.985, radius) * (1.0 - smoothstep(0.985, 0.999, radius)));
	float axis = min(abs(p.x), abs(p.y));
	float reach = max(abs(p.x), abs(p.y));
	float stroke = 1.0 - smoothstep(0.004, 0.004 + max(fwidth(axis), 0.003), axis);
	float arms = stroke * smoothstep(0.042, 0.066, reach) * (1.0 - smoothstep(0.46, 0.63, reach));
	float dot_ink = 1.0 - smoothstep(0.018, 0.022 + edge, radius);
	glass = mix(glass, vec3(0.035, 0.045, 0.05), arms * 0.90);
	glass = mix(glass, vec3(0.96, 0.86, 0.61), dot_ink);
	COLOR = vec4(mix(rim, glass, inner), circle * opacity);
}
