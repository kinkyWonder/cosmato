shader_type sky;

// Orbital backdrop: deep space seen from Earth orbit. Navy-violet base, a
// tilted Milky Way band with soft nebula, two star layers and a large sun
// (disk, corona and wide glare) placed at the first directional light.
// Cheap enough for gl_compatibility on phones (sky is cached as radiance).

uniform vec3 deep_color : source_color = vec3(0.018, 0.020, 0.045);
uniform vec3 band_color : source_color = vec3(0.10, 0.10, 0.17);
uniform vec3 nebula_color : source_color = vec3(0.22, 0.13, 0.24);
uniform vec3 nebula_color2 : source_color = vec3(0.10, 0.16, 0.28);
uniform vec3 sun_color : source_color = vec3(1.0, 0.92, 0.80);
uniform float sun_size_deg = 3.2;
uniform float sun_intensity = 24.0;
uniform vec3 band_axis = vec3(0.35, 1.0, 0.5);

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 5; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return s;
}

float stars(vec3 dir, float scale, float threshold) {
	vec3 cell = floor(dir * scale);
	float h = hash3(cell);
	float lit = step(threshold, h);
	vec3 jitter = vec3(hash3(cell + 3.1), hash3(cell + 7.7), hash3(cell + 1.3)) * 0.6 + 0.2;
	vec3 centre = (cell + jitter) / scale;
	float d = length(dir - normalize(centre)) * scale;
	return lit * smoothstep(0.5, 0.0, d) * (0.35 + 0.65 * fract(h * 91.7));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float b = 1.0 - abs(dot(d, normalize(band_axis)));
	float band = pow(b, 6.0);
	float neb = fbm(d * 3.2);
	float neb2 = fbm(d * 7.0 + 4.0);
	vec3 col = deep_color;
	col += band_color * band * (0.6 + neb);
	col += nebula_color * pow(neb, 3.0) * band * 1.4;
	col += nebula_color2 * pow(neb2, 4.0) * (0.3 + band) * 0.8;
	// dust lane through the band
	col *= 1.0 - 0.55 * smoothstep(0.55, 0.75, fbm(d * 5.0 + 11.0)) * band;
	float star_boost = 1.0 + band * 2.0;
	col += vec3(0.92, 0.94, 1.0) * stars(d, 300.0, 0.9955) * 1.3 * star_boost;
	col += vec3(1.0, 0.92, 0.85) * stars(d, 140.0, 0.9975) * 2.0;
	col += vec3(0.80, 0.88, 1.0) * stars(d, 60.0, 0.9988) * 3.0;

	if (LIGHT0_ENABLED) {
		float c = max(dot(d, LIGHT0_DIRECTION), 0.0);
		float r = cos(radians(sun_size_deg));
		float disk = smoothstep(r - 0.00015, r + 0.00025, c);
		float corona = pow(c, 900.0) * 3.0 + pow(c, 160.0) * 0.9;
		float glare = pow(c, 18.0) * 0.18 + pow(c, 4.0) * 0.05;
		col = mix(col, sun_color * sun_intensity, disk);
		col += sun_color * (corona + glare);
	}
	COLOR = col;
}
