shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

// Earth seen from orbit for the Fregat map. Procedural continents, ice caps,
// two cloud layers, a soft day/night terminator with city lights, sun glint on
// the oceans and an atmospheric rim. sun_dir points from the planet to the sun.

uniform vec3 sun_dir = vec3(-0.3, 0.35, -0.9);
uniform vec3 ocean_deep : source_color = vec3(0.020, 0.060, 0.170);
uniform vec3 ocean_shallow : source_color = vec3(0.050, 0.180, 0.320);
uniform vec3 land_low : source_color = vec3(0.140, 0.210, 0.090);
uniform vec3 land_high : source_color = vec3(0.420, 0.360, 0.260);
uniform vec3 ice : source_color = vec3(0.86, 0.90, 0.96);
uniform vec3 atmo_color : source_color = vec3(0.35, 0.60, 1.0);
uniform vec3 city_color : source_color = vec3(1.0, 0.62, 0.28);
uniform float sun_strength = 1.35;

varying vec3 local_dir;
varying vec3 world_normal;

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

float fbm(vec3 p, int octaves) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < octaves; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(3.1, 1.7, 8.3);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	local_dir = normalize(VERTEX);
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 p = normalize(local_dir);
	vec3 n = normalize(world_normal);
	vec3 s = normalize(sun_dir);

	float h = fbm(p * 2.6 + vec3(5.0), 7) + (fbm(p * 14.0, 3) - 0.5) * 0.08;
	float landm = smoothstep(0.475, 0.485, h);
	float shore = smoothstep(0.42, 0.475, h) * (1.0 - landm);
	vec3 ocean = mix(ocean_deep, ocean_shallow, shore);
	float rough = fbm(p * 9.0, 4);
	vec3 land = mix(land_low, land_high, smoothstep(0.50, 0.62, h + (rough - 0.5) * 0.25));
	land = mix(land, vec3(0.62, 0.52, 0.36), smoothstep(0.58, 0.72, fbm(p * 5.0 + 9.0, 4)) * 0.6);
	float lat = abs(p.y);
	float polar = smoothstep(0.80, 0.86, lat + rough * 0.06);
	vec3 surf = mix(ocean, land, landm);
	surf = mix(surf, ice, polar);

	vec3 q = p * 4.0 + vec3(fbm(p * 3.0 + 2.0, 3), fbm(p * 3.0 + 7.0, 3), 0.0) * 1.6;
	float cloud = smoothstep(0.44, 0.70, fbm(q, 5));
	cloud = max(cloud, smoothstep(0.62, 0.80, fbm(p * 11.0 + 3.0, 3)) * 0.6);
	surf = mix(surf, vec3(0.93, 0.95, 0.98), cloud * 0.92);

	float ndl = dot(n, s);
	float day = smoothstep(-0.08, 0.30, ndl);
	vec3 lit = surf * (0.12 + sun_strength * max(ndl, 0.0)) * day + surf * 0.025;
	// warm terminator band
	lit += vec3(0.9, 0.45, 0.25) * smoothstep(0.15, 0.0, abs(ndl)) * 0.10 * (1.0 - cloud * 0.5);

	// ocean glint
	vec3 view_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 hv = normalize(s + view_w);
	float glint = pow(max(dot(n, hv), 0.0), 900.0) * (1.0 - landm) * (1.0 - cloud);
	lit += vec3(1.0, 0.93, 0.8) * glint * 0.6 * day;

	// city lights on the night side
	float city = step(0.72, vnoise(p * 140.0)) * smoothstep(0.55, 0.75, fbm(p * 18.0, 3));
	lit += city_color * city * landm * (1.0 - polar) * (1.0 - cloud) * (1.0 - day) * 0.9;

	// atmosphere rim, brighter on the day side
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.6);
	// thin haze over the whole disc softens the colours like a photo from orbit
	lit = mix(lit, atmo_color * 0.55 * max(ndl, 0.0), 0.18 * day);
	float atmo_lit = smoothstep(-0.25, 0.45, ndl);
	lit = mix(lit, atmo_color * 1.2 * atmo_lit, fres * 0.8 * atmo_lit);
	ALBEDO = lit;
}
