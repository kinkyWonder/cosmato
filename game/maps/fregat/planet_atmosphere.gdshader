shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, shadows_disabled;

// Outer glow shell around the Earth. Drawn from the inside faces so it only
// shows as a halo past the limb; fades to nothing on the night side.

uniform vec3 tint : source_color = vec3(0.35, 0.62, 1.0);
uniform vec3 sun_dir = vec3(-0.3, 0.35, -0.9);
uniform float strength = 1.6;
uniform float inner = 0.965; // planet radius / shell radius

varying vec3 world_normal;

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// inside faces: NORMAL points inward, so flip for the facing term
	float facing = clamp(dot(-NORMAL, VIEW), 0.0, 1.0);
	// how far past the planet limb this ray is (0 at limb, 1 at the shell edge)
	float sinang = sqrt(1.0 - facing * facing);
	float edge = clamp((sinang - inner) / (1.0 - inner), 0.0, 1.0);
	float glow = pow(1.0 - edge, 3.0) * step(inner * 0.97, sinang);
	float lit = smoothstep(-0.35, 0.5, dot(normalize(world_normal), normalize(sun_dir)));
	ALBEDO = tint * glow * lit * strength;
}
