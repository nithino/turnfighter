shader_type spatial;
// Sea and lakes: moving ripples, sky reflection, clear shallows and foam at the shore.
// Depth comes from the height map instead of the depth buffer: cheaper, and it
// works in all three renderers.

render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D bump_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;
uniform sampler2D map_tex : filter_linear, repeat_disable;
uniform float map_size = 8000.0;
uniform vec3 haze : source_color = vec3(0.700, 0.790, 0.870);  // same as in sky.gdshader

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	vec2 uv = p / map_size + 0.5;
	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	float depth = mix(40.0, max(-texture(map_tex, uv).r, 0.0), inside.x * inside.y);

	// Long swell, waves and ripples. Each fades before it gets smaller than a pixel.
	vec2 s = (texture(bump_tex, p * 0.0041 + TIME * vec2(0.0050, 0.0031)).rg - 0.5) * 0.55;
	s += (texture(bump_tex, p.yx * 0.0171 - TIME * vec2(0.0120, 0.0070)).gr - 0.5) * 0.65 * (1.0 - clamp(dist / 5000.0, 0.0, 1.0));
	s += (texture(bump_tex, p * 0.0830 + TIME * vec2(-0.0310, 0.0240)).rg - 0.5) * 0.55 * (1.0 - clamp(dist / 900.0, 0.0, 1.0));
	s *= mix(0.35, 1.0, clamp(depth / 14.0, 0.0, 1.0));  // calmer by the shore and on lakes
	vec3 n = normalize(vec3(s.x, 1.6, s.y));

	float patches = texture(noise_tex, p * 0.00043).r;
	vec3 deep = mix(vec3(0.006, 0.034, 0.055), vec3(0.010, 0.052, 0.072), patches);
	vec3 col = mix(vec3(0.045, 0.190, 0.180), deep, 1.0 - exp(-depth * 0.17));

	// Foam: a broken line that washes in and out along the shore.
	float wash = sin(TIME * 0.55 + patches * 40.0) * 0.35;
	float lace = texture(noise_tex, p * 0.061 + TIME * 0.004).g;
	float foam = (1.0 - smoothstep(0.25, 1.5 + wash, depth)) * smoothstep(0.40, 0.62, lace);
	foam *= 1.0 - clamp(dist / 6000.0, 0.0, 1.0);

	ALBEDO = mix(col, vec3(0.75, 0.80, 0.82), foam);
	// The Compatibility renderer works in sRGB colours; the numbers above are linear.
	if (OUTPUT_IS_SRGB) {
		ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(1.0 / 2.2));
	}
	ROUGHNESS = mix(mix(0.10, 0.30, clamp(dist / 5000.0, 0.0, 1.0)), 0.9, foam);
	SPECULAR = 0.5;
	ALPHA = clamp(max(0.30 + depth * 0.075, foam), 0.0, 1.0) * smoothstep(0.0, 0.25, depth);
	// Normal haze, plus enough at the horizon that sea and sky meet without a hard line.
	FOG = vec4(haze, 1.0 - exp(-dist * 0.00007 - pow(dist / 19000.0, 4.0)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
