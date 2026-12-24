shader_type spatial;
// Land: beach, grass, forest floor, rock on steep slopes, snow on the tops.
// All variation comes from one small noise texture, so it is cheap enough for
// graphics built into the processor.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D bump_tex : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D map_tex : filter_linear, repeat_disable;  // r: height (m), g: forest 0..1
uniform float map_size = 8000.0;
uniform float forest_floor = 0.85;  // how dark the woods are; lower when few trees are drawn

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
}

void fragment() {
	float dist = length(VERTEX);
	vec2 p = wpos.xz;
	// Large to small. The scales share no common factor, so repeats do not line up.
	float big = texture(noise_tex, p * 0.00061).r;
	float mid = texture(noise_tex, p.yx * 0.0053 + 0.37).g;
	float small = mix(texture(noise_tex, p * 0.047).r, 0.5, clamp(dist / 2500.0, 0.0, 1.0));
	float fine = mix(texture(noise_tex, p.yx * 0.43).g, 0.5, clamp(dist / 260.0, 0.0, 1.0));

	vec3 n = normalize(wnrm);
	float slope = 1.0 - n.y;
	float h = wpos.y + (mid - 0.5) * 34.0 + (big - 0.5) * 30.0;

	vec3 lush = vec3(0.060, 0.105, 0.026);
	vec3 dry = vec3(0.170, 0.155, 0.062);
	vec3 col = mix(lush, dry, smoothstep(0.34, 0.68, big * 0.55 + mid * 0.45));
	col = mix(col, vec3(0.115, 0.085, 0.052), smoothstep(0.62, 0.74, mid) * 0.45);  // bare earth
	float forest = texture(map_tex, p / map_size + 0.5).g;
	col = mix(col, vec3(0.024, 0.043, 0.016), smoothstep(0.25, 0.75, forest + (small - 0.5) * 0.5) * forest_floor);

	vec3 stone = mix(vec3(0.120, 0.108, 0.095), vec3(0.265, 0.245, 0.220), small * 0.6 + mid * 0.4);
	float rocky = clamp(smoothstep(0.085, 0.19, slope + (small - 0.5) * 0.09 + (mid - 0.5) * 0.06) + smoothstep(92.0, 128.0, h), 0.0, 1.0);
	col = mix(col, stone, rocky);

	// Beach, wet and darker at the water's edge.
	float shore = wpos.y + (small - 0.5) * 2.2;
	vec3 sand = mix(vec3(0.200, 0.160, 0.105), vec3(0.470, 0.390, 0.260), smoothstep(0.2, 1.5, shore));
	col = mix(sand, col, smoothstep(2.4, 4.6, shore + (mid - 0.5) * 2.5));

	float white = smoothstep(138.0, 158.0, h) * (1.0 - smoothstep(0.14, 0.28, slope));
	col = mix(col, vec3(0.80, 0.83, 0.88), white);

	col *= 0.66 + 0.68 * (small * 0.45 + fine * 0.55);

	// Bumps near the camera.
	float near = 1.0 - clamp(dist / 900.0, 0.0, 1.0);
	if (near > 0.0) {
		vec2 b = (texture(bump_tex, p * 0.043).rg - 0.5) * 0.9;
		b += (texture(bump_tex, p.yx * 0.31).gr - 0.5) * (1.0 - clamp(dist / 160.0, 0.0, 1.0));
		n = normalize(n + vec3(b.x, 0.0, b.y) * near * (0.7 + rocky));
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = col;
	// The Compatibility renderer works in sRGB colours; the numbers above are linear.
	if (OUTPUT_IS_SRGB) {
		ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(1.0 / 2.2));
	}
	ROUGHNESS = mix(0.95, 0.65, white);
	SPECULAR = 0.25;
}
