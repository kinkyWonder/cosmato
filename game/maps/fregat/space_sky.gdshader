shader_type sky;

// Deep-space backdrop for the Fregat map: navy gradient, faint nebula and
// two layers of hashed stars. Cheap enough for gl_compatibility on phones.

uniform vec3 deep_color : source_color = vec3(0.020, 0.024, 0.055);
uniform vec3 band_color : source_color = vec3(0.075, 0.090, 0.170);
uniform vec3 nebula_color : source_color = vec3(0.16, 0.10, 0.22);
uniform float star_density = 0.9965;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float stars(vec3 dir, float scale, float threshold) {
	vec3 cell = floor(dir * scale);
	float h = hash(cell);
	float lit = step(threshold, h);
	vec3 centre = (cell + 0.5) / scale;
	float d = length(dir - normalize(centre)) * scale;
	return lit * smoothstep(0.55, 0.0, d) * (0.5 + 0.5 * fract(h * 91.7));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float band = exp(-pow(d.y * 2.4 + 0.25, 2.0));
	vec3 col = mix(deep_color, band_color, band);
	float neb = 0.5 + 0.5 * sin(d.x * 5.0 + sin(d.z * 7.0) + d.y * 3.0);
	col += nebula_color * pow(neb, 6.0) * band * 0.6;
	col += vec3(0.95, 0.96, 1.0) * stars(d, 260.0, star_density) * 1.6;
	col += vec3(0.80, 0.86, 1.0) * stars(d, 120.0, 0.9985) * 2.2;
	COLOR = col;
}
