shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float impairment : hint_range(0.0, 1.6) = 0.0;
uniform float whiteout : hint_range(0.0, 0.3) = 0.0;

void fragment() {
	vec2 center = SCREEN_UV - vec2(0.5);
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 radial = center * aspect;
	float curvature = dot(radial, radial);
	vec2 uv = vec2(0.5) + center * (1.0 + 0.13 * curvature * impairment);
	vec2 jitter = vec2(1.0, 0.42 + 0.12 * sin(TIME * 5.2));
	vec2 shift = jitter * impairment * clamp(SCREEN_PIXEL_SIZE.x * 23.0, 0.010, 0.027);
	float blur = impairment * 1.05;

	vec3 central = textureLod(scene_color, clamp(uv, 0.0, 1.0), blur).rgb;
	vec3 first = textureLod(scene_color, clamp(uv + shift, 0.0, 1.0), blur + 0.32).rgb;
	vec3 second = textureLod(scene_color, clamp(uv - shift * 0.82, 0.0, 1.0), blur + 0.32).rgb;
	vec3 triple = central * 0.50 + first * 0.28 + second * 0.22;
	vec3 result = mix(central, triple, clamp(impairment * 0.82, 0.0, 1.0));
	float gray = dot(result, vec3(0.2126, 0.7152, 0.0722));
	result = mix(result, vec3(gray), clamp(impairment * 0.20, 0.0, 0.4));
	COLOR = vec4(mix(result, vec3(0.93, 0.95, 0.97), whiteout), 1.0);
}
