shader_type spatial;
render_mode diffuse_lambert_wrap, specular_schlick_ggx;

// A common ceramic response for architecture, character accents and gear.
// Soften the texture, not the HUD or silhouettes: no extra full-screen pass.
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D grain : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_relief = false;
uniform bool textured = false;
uniform bool world_projection = false;
uniform bool series_paint = false;
uniform bool painted = false;
uniform bool linear_paint = false;
uniform float relief = 0.53;
uniform float luminous = 0.0;
uniform float rim = 0.085;
uniform float enamel = 0.0;
uniform vec3 uv_scale = vec3(1.0);

void vertex() {
	if (world_projection) {
		// Cafeteria's static batches use triplanar textures: they have
		// no authored UV channel. Project each flat face once per vertex
		// rather than paying for three texture fetches per pixel.
		vec3 pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz * uv_scale;
		vec3 axis = abs(MODEL_NORMAL_MATRIX * NORMAL);
		UV = (axis.y > max(axis.x, axis.z)) ? pos.xz :
			((axis.x > axis.z) ? pos.zy : pos.xy);
	} else {
		UV *= uv_scale.xy;
	}
	if (painted && OUTPUT_IS_SRGB && linear_paint) {
		COLOR.rgb = 1.055 * pow(max(COLOR.rgb, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055;
	}
}

void fragment() {
	vec3 base = tint.rgb * (painted ? max(COLOR.rgb, vec3(0.0)) : vec3(1.0));
	if (series_paint) {
		// Match vertex-painted pieces to the same ceramic palette.
		float value = dot(base, vec3(0.32, 0.53, 0.15));
		float highlight = smoothstep(0.48, 0.90, value);
		vec3 graphite = mix(vec3(0.105, 0.145, 0.215), vec3(0.36, 0.44, 0.57), clamp(value * 1.9, 0.0, 1.0));
		base = mix(graphite, vec3(0.89, 0.70, 0.46), highlight);
	}
	if (textured) {
		vec3 texel = texture(grain, UV, 0.72).rgb;
		base *= mix(vec3(0.925), texel, relief);
	}
	if (has_relief) {
		NORMAL_MAP = texture(relief_map, UV, 0.75).rgb;
		NORMAL_MAP_DEPTH = 0.21;
	}
	float edge = 1.0 - clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0);
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y * 0.5 + 0.5;
	vec3 clay = mix(base, vec3(0.59, 0.69, 0.82), 0.052);
	vec3 ambient = mix(vec3(0.14, 0.19, 0.30), vec3(0.98, 0.87, 0.72), up);
	ALBEDO = clay * (0.83 - 0.50 * luminous);
	ROUGHNESS = 0.83 - enamel * 0.22;
	SPECULAR = 0.20 + enamel * 0.14;
	EMISSION = clay * (0.078 + 0.72 * luminous)
		+ ambient * (0.018 + rim * edge * edge * (0.4 + 0.6 * up));
}
