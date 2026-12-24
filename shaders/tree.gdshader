shader_type spatial;
// Trees. Vertex colour: rgb = bark or leaf colour, a = 1 on leaves.
// Each tree gets its own tint from where it stands.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

varying vec3 tint;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float r = fract(sin(dot(floor(at.xz), vec2(12.9898, 78.233))) * 43758.5453);
	float g = fract(r * 57.31);
	vec3 leaf = COLOR.rgb * mix(vec3(0.72, 0.78, 0.70), vec3(1.35, 1.18, 0.95), r) * (0.8 + 0.4 * g);
	tint = mix(COLOR.rgb, leaf, COLOR.a);
}

void fragment() {
	ALBEDO = tint;
	// The Compatibility renderer works in sRGB colours; the numbers above are linear.
	if (OUTPUT_IS_SRGB) {
		ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(1.0 / 2.2));
	}
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
}
