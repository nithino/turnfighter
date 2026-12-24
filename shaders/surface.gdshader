shader_type spatial;
// Man-made ground and walls: a plain colour broken up by wear and stains.
// Optional tyre rubber on the runway's touchdown zones.

uniform vec4 paint : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.9;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float wear : hint_range(0.0, 1.0) = 0.4;
uniform float rubber : hint_range(0.0, 1.0) = 0.0;
uniform float slabs = 0.0;               // metres between joints, 0 = none
uniform vec2 runway_half = vec2(22.0, 1400.0);
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
}

void fragment() {
	vec3 a = abs(wnrm);
	vec2 p = a.y > 0.5 ? wpos.xz : (a.x > a.z ? wpos.zy : wpos.xy);
	float dist = length(VERTEX);
	float big = texture(noise_tex, p * 0.011).r;
	float mid = texture(noise_tex, p.yx * 0.093).g;
	float grit = mix(texture(noise_tex, p * 1.7).r, 0.5, clamp(dist / 60.0, 0.0, 1.0));
	vec3 col = paint.rgb * (1.0 + ((big - 0.5) * 0.9 + (mid - 0.5) * 0.7 + (grit - 0.5) * 0.8) * wear);
	if (slabs > 0.0) {
		vec2 f = abs(fract(p / slabs) - 0.5) * slabs;
		float joint = smoothstep(slabs * 0.5 - 0.09, slabs * 0.5 - 0.03, max(f.x, f.y));
		col *= 1.0 - joint * 0.4 * (1.0 - clamp(dist / 300.0, 0.0, 1.0));
	}
	if (rubber > 0.0 && a.y > 0.5) {
		// Skid marks: long streaks either side of the centre line, 150-600 m in from each end.
		float along = runway_half.y - abs(wpos.z);
		float zone = smoothstep(60.0, 260.0, along) * (1.0 - smoothstep(420.0, 800.0, along));
		float across = exp(-pow((abs(wpos.x) - 4.0) / 3.2, 2.0));
		float streaks = texture(noise_tex, vec2(wpos.x * 0.31, wpos.z * 0.0021)).r;
		col *= 1.0 - rubber * zone * across * smoothstep(0.30, 0.62, streaks) * 0.75;
	}
	ALBEDO = max(col, vec3(0.0));
	ROUGHNESS = clamp(roughness_base + (mid - 0.5) * 0.2, 0.05, 1.0);
	METALLIC = metallic_base;
	SPECULAR = 0.4;
}
