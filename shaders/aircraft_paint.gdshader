shader_type spatial;
// Aircraft paint with procedural surface detail, no textures needed:
// panel lines (recessed), rivet rows (domed), fasteners, airflow grime streaks,
// exhaust soot, oil stains on the belly, a non-slip walkway on the wing root
// and worn paint on leading edges. Works in Forward+, Mobile and Compatibility.
//
// The mesh carries its position in aircraft space in UV (x, y) and UV2.x (z),
// written by mesh_builder.gd, so the pattern stays put on moving parts.

render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 paint : source_color = vec4(0.85, 0.12, 0.1, 1.0);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.32;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.15;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.5;
uniform vec3 panel_spacing = vec3(0.95, 0.42, 0.78);   // x, y, z
uniform vec3 panel_phase = vec3(0.47, 0.13, 0.31);
uniform float line_width = 0.0035;
uniform float line_depth = 0.0008;
uniform float rivet_pitch = 0.055;
uniform float rivet_radius = 0.0042;
uniform float rivet_offset = 0.014;
uniform float detail_strength : hint_range(0.0, 1.0) = 1.0;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.35;
uniform float soot_amount : hint_range(0.0, 1.0) = 0.0;     // exhaust staining (fuselage)
uniform float walkway : hint_range(0.0, 1.0) = 0.0;         // wing root non-slip area
uniform float edge_wear : hint_range(0.0, 1.0) = 0.4;
uniform vec3 metal_color : source_color = vec3(0.62, 0.63, 0.65);

varying vec3 apos;
varying vec3 anrm;

void vertex() {
	apos = vec3(UV.x, UV.y, UV2.x);
	anrm = NORMAL;
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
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
	return vnoise(p) * 0.55 + vnoise(p * 2.03) * 0.3 + vnoise(p * 4.1) * 0.15;
}

// Distance (metres) to the nearest line of a family spaced `sp` apart.
float line_dist(float c, float sp, float ph) {
	float f = fract((c - ph) / sp);
	return min(f, 1.0 - f) * sp;
}

// One family of panel lines along `axis`, with a rivet row beside each line.
// Returns vec2(line mask, rivet dome height 0..1).
vec2 family(float c, float sp, float ph, float along, float n_axis, float fw_c, float fw_a) {
	// lines exist where the surface cuts the plane family steeply
	float steep = 1.0 - smoothstep(0.5, 0.82, abs(n_axis));
	float d = line_dist(c, sp, ph);
	float aa = max(fw_c, 1e-5);
	float lm = 1.0 - smoothstep(line_width * 0.5, line_width * 0.5 + aa * 1.5, d);
	lm *= 1.0 - smoothstep(line_width * 0.6, line_width * 3.0, fw_c);   // fade when tiny on screen
	// rivets: a row at rivet_offset from the line, spaced along the line
	float dr = abs(d - rivet_offset);
	float t = fract(along / rivet_pitch) - 0.5;
	float rd = length(vec2(dr, t * rivet_pitch));
	float rv = 1.0 - smoothstep(rivet_radius * 0.4, rivet_radius, rd);
	rv *= 1.0 - smoothstep(rivet_radius * 0.5, rivet_radius * 1.6, max(fw_c, fw_a));
	return vec2(lm, rv) * steep;
}

void fragment() {
	vec3 p = apos;
	vec3 n = normalize(anrm);
	vec3 fw = fwidth(p);

	// Panel lines: three plane families; each line also carries a rivet row.
	// "along" is the coordinate that runs along the line on this surface.
	float along_x = abs(n.y) > abs(n.z) ? p.z : p.y;
	float along_y = abs(n.x) > abs(n.z) ? p.z : p.x;
	float along_z = abs(n.x) > abs(n.y) ? p.y : p.x;
	vec2 fx = family(p.x, panel_spacing.x, panel_phase.x, along_x, n.x, fw.x, abs(n.y) > abs(n.z) ? fw.z : fw.y);
	vec2 fy = family(p.y, panel_spacing.y, panel_phase.y, along_y, n.y, fw.y, abs(n.x) > abs(n.z) ? fw.z : fw.x);
	// stagger the ring lines a little per longitudinal panel so it reads less like a grid
	float stag = (hash3(floor(vec3(p.x / panel_spacing.x, p.y / panel_spacing.y, 0.0))) - 0.5) * 0.18;
	vec2 fz = family(p.z + stag, panel_spacing.z, panel_phase.z, along_z, n.z, fw.z, abs(n.x) > abs(n.y) ? fw.y : fw.x);
	float lines = max(max(fx.x, fy.x), fz.x) * detail_strength;
	float rivets = max(max(fx.y, fy.y), fz.y) * detail_strength;

	// Grime: streaks stretched along the airflow (+Z), heavier on the belly.
	float streak = fbm(vec3(p.x * 9.0, p.y * 9.0, p.z * 0.9));
	float blotch = fbm(p * 2.3);
	float belly = smoothstep(0.0, -0.7, p.y) * smoothstep(-0.2, -0.9, n.y);
	float grime = grime_amount * (0.25 * blotch + 0.35 * streak * streak + 0.6 * belly * streak);

	// Exhaust soot: from the stacks (z -3.95..-2.75, y ~0.2) streaming back along the sides.
	float soot = 0.0;
	if (soot_amount > 0.0) {
		float behind = smoothstep(-4.05, -3.6, p.z) * (1.0 - smoothstep(-2.4, 0.6, p.z));
		float spread = 0.1 + (p.z + 4.0) * 0.06;
		float vert = exp(-pow((p.y - 0.18 + (p.z + 4.0) * 0.03) / spread, 2.0));
		float side = smoothstep(0.25, 0.7, abs(n.x));
		soot = soot_amount * behind * vert * side * (0.55 + 0.45 * streak);
	}

	// Leading-edge wear: paint chipped to bare metal where the surface faces forward.
	float facing = smoothstep(0.75, 0.97, -n.z);
	float chips = smoothstep(0.62, 0.7, fbm(p * 38.0)) * facing * edge_wear;

	// Walkway: dark non-slip patch on top of the wing roots, with a painted border.
	float walk = 0.0;
	float walk_border = 0.0;
	if (walkway > 0.0) {
		float ax = abs(p.x);
		float in_x = smoothstep(0.62, 0.64, ax) * (1.0 - smoothstep(1.4, 1.42, ax));
		float in_z = smoothstep(-0.55, -0.53, p.z) * (1.0 - smoothstep(0.75, 0.77, p.z));
		float top = smoothstep(0.75, 0.9, n.y);
		walk = in_x * in_z * top * walkway;
		float bx = smoothstep(0.58, 0.6, ax) * (1.0 - smoothstep(1.46, 1.48, ax));
		float bz = smoothstep(-0.6, -0.58, p.z) * (1.0 - smoothstep(0.8, 0.82, p.z));
		walk_border = clamp(bx * bz * top * walkway - walk, 0.0, 1.0);
	}

	vec3 col = paint.rgb;
	float rough = roughness_base;
	float metal = metallic_base;
	float coat = clearcoat_amount;

	col = mix(col, metal_color, chips);
	metal = mix(metal, 0.9, chips);
	rough = mix(rough, 0.3, chips);
	col *= 1.0 - grime * 0.45;
	rough = mix(rough, 0.75, grime);
	col = mix(col, vec3(0.05, 0.045, 0.04), clamp(soot, 0.0, 0.85));
	rough = mix(rough, 0.85, soot);
	coat *= 1.0 - clamp(soot + grime, 0.0, 1.0);
	col = mix(col, vec3(0.08, 0.08, 0.085), walk);
	rough = mix(rough, 0.95, walk);
	col = mix(col, vec3(0.92, 0.9, 0.85), walk_border);
	// panel seams catch dirt; rivet heads are slightly lighter where paint is thin
	col *= 1.0 - lines * 0.55;
	col = mix(col, col * 1.12 + 0.02, rivets * 0.6);
	rough = mix(rough, 0.6, lines);

	// Bump: seams are recessed, rivets are domed; walkway is grainy.
	float h = -lines * line_depth + rivets * 0.0005;
	h += walk * (vnoise(p * 900.0) - 0.5) * 0.0004;
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	if (abs(det) > 1e-12) {
		vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
		NORMAL = normalize(abs(det) * NORMAL - grad);
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.5;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.15;
}
