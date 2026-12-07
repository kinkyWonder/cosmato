shader_type sky;

uniform vec3 space_top : source_color = vec3(0.065, 0.075, 0.165);
uniform vec3 space_horizon : source_color = vec3(0.145, 0.135, 0.285);
uniform vec3 nebula_violet : source_color = vec3(0.320, 0.210, 0.490);
uniform vec3 nebula_coral : source_color = vec3(0.550, 0.310, 0.380);
uniform vec3 nebula_cyan : source_color = vec3(0.180, 0.370, 0.520);

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
	vec3 col = mix(space_horizon, space_top, smoothstep(0.32, 0.95, h));

	float n1 = noise3(dir * 2.6 + vec3(1.2, -0.5, 0.8));
	float n2 = noise3(dir * 5.4 - vec3(0.4, 1.7, 2.1));
	float neb = smoothstep(0.40, 0.85, n1 * 0.65 + n2 * 0.35);
	col += nebula_violet * neb * 0.44;
	col += nebula_cyan * smoothstep(0.48, 0.88, n2) * 0.26;
	col += nebula_coral * smoothstep(0.54, 0.92, noise3(dir * 3.5 + 4.0)) * 0.22;

	if (!AT_CUBEMAP_PASS) {
		vec3 star_cell = floor(dir * 220.0);
		float s = hash31(star_cell);
		if (s > 0.986) {
			vec3 center = normalize(star_cell + 0.5);
			float d = length(dir - center) * 220.0;
			float twinkle = 0.75 + 0.25 * sin(TIME * 2.2 + s * 80.0);
			float bright = smoothstep(0.42, 0.02, d) * twinkle;
			vec3 star_col = mix(vec3(0.82, 0.88, 1.0), vec3(1.0, 0.84, 0.76), fract(s * 31.7));
			col += star_col * bright * 1.35;
		}
	}
	COLOR = col;
}
