shader_type sky;
// Clear-day sky with a sun, haze along the horizon and thin high cloud.
// It does not use TIME, so Godot renders the reflections once and reuses them.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 zenith : source_color = vec3(0.115, 0.270, 0.580);
uniform vec3 middle : source_color = vec3(0.330, 0.540, 0.810);
uniform vec3 haze : source_color = vec3(0.700, 0.790, 0.870);
uniform float brightness = 1.0;

void sky() {
	float up = EYEDIR.y;
	vec3 col = mix(middle, zenith, smoothstep(0.08, 0.75, up));
	col = mix(haze, col, 1.0 - exp(-max(up, 0.0) * 8.5));

	vec3 to_sun = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	float d = max(dot(EYEDIR, to_sun), 0.0);
	vec3 warm = vec3(1.0, 0.90, 0.74);
	col += warm * (pow(d, 7.0) * 0.10 + pow(d, 90.0) * 0.28);

	if (up > 0.015) {
		// Two layers seen on a flat ceiling, so they bunch up toward the horizon.
		vec2 q = EYEDIR.xz / (up + 0.10);
		float streak = texture(noise_tex, q * vec2(0.055, 0.16) + 0.21).r;
		float body = texture(noise_tex, q.yx * 0.047 + 0.63).g;
		float c = smoothstep(0.50, 0.86, streak * 0.55 + body * 0.55) * smoothstep(0.015, 0.22, up);
		col = mix(col, vec3(0.93, 0.95, 0.98) + warm * pow(d, 12.0) * 0.4, c * 0.62);
	}
	if (!AT_CUBEMAP_PASS) {
		// The sun itself, softened at the edge. The light source adds its own shine on surfaces.
		col += warm * smoothstep(0.99985, 0.99996, d) * 14.0;
	}
	COLOR = col * brightness;
}
