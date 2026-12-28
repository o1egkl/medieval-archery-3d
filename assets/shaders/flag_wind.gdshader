shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec4 flag_color : source_color = vec4(0.82, 0.18, 0.16, 1.0);
uniform vec4 stripe_color : source_color = vec4(0.95, 0.80, 0.20, 1.0);
uniform vec2 cloth_size = vec2(2.4, 0.72);
uniform float wind_speed = 0.0;
uniform float wave_phase = 0.0;

void vertex() {
	// Local +Z points down, +X points right. The hoist stays at X = 0.
	float u = clamp(VERTEX.x / cloth_size.x + 0.5, 0.0, 1.0);
	float strength = clamp(abs(wind_speed) / 8.0, 0.0, 1.0);
	float angle = 1.51 * (1.0 - strength) / (1.0 + 1.4 * strength);
	float drop = sin(angle);
	float reach = cos(angle);
	float along = cloth_size.x * u;
	float across = VERTEX.z;
	// Fold the width towards the pole in calm air, leaving a visible hanging edge.
	float fold = smoothstep(0.0, 0.36, u) * drop;
	float x = along * reach + (0.5 * cloth_size.y - across) * fold;
	VERTEX.x = wind_speed < 0.0 ? -x : x;
	// Mirroring reverses the triangle winding on the two-sided mesh.
	if (wind_speed < 0.0) {
		NORMAL = -NORMAL;
	}
	VERTEX.z = along * drop + across * (1.0 - fold);
	float wave = sin(wave_phase - u * 7.5 + UV.y * 1.8);
	float ripple = cos(wave_phase * 1.6 - u * 13.0);
	float amp = cloth_size.y * strength * u * u;
	VERTEX.y += (wave + 0.35 * ripple) * amp * 0.28;
	VERTEX.z += sin(wave_phase * 0.7 - u * 4.5) * amp * 0.09;
}

void fragment() {
	// Heraldic horizontal stripe accent + subtle cloth fold shading
	float stripe = step(0.42, UV.y) * (1.0 - step(0.58, UV.y));
	vec3 col = mix(flag_color.rgb, stripe_color.rgb, stripe * 0.85);
	float sheen = 0.92 + 0.08 * sin(UV.x * 16.0);
	ALBEDO = col * sheen;
	ROUGHNESS = 0.82;
}
