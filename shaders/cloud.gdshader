shader_type spatial;
// Cumulus made of soft puffs that always face the camera, lit from the sun side.
// INSTANCE_CUSTOM: x = height inside the cloud 0..1, y = random, z = density.

render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 lit : source_color = vec3(1.0, 0.985, 0.96);
uniform vec3 shade : source_color = vec3(0.60, 0.67, 0.77);

varying flat vec3 puff;
varying flat vec2 sun2d;
varying float fade;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), 1.0);
	vec3 to_cam = CAMERA_POSITION_WORLD - centre;
	float dist = length(to_cam);
	vec3 z = to_cam / max(dist, 0.01);
	vec3 x = normalize(cross(abs(z.y) > 0.98 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), z));
	vec3 y = cross(z, x);
	vec3 world = centre + x * VERTEX.x * size.x + y * VERTEX.y * size.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	puff = INSTANCE_CUSTOM.xyz;
	sun2d = vec2(dot(sun_dir, x), dot(sun_dir, y));
	// Thin out when flying into it, instead of a sheet popping across the screen.
	fade = smoothstep(0.35, 1.4, dist / size.x);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	q.y = -q.y;
	float r = length(q);
	float ragged = texture(noise_tex, UV * 0.23 + puff.y * 7.0).r * 0.65 + texture(noise_tex, UV * 0.71 + puff.y * 3.0).g * 0.35;
	float a = smoothstep(1.0, 0.25, r + (ragged - 0.5) * 1.15) * smoothstep(1.0, 0.86, r);
	float light = clamp(0.30 + puff.x * 0.55 + dot(q, sun2d) * 0.30 + (ragged - 0.5) * 0.45, 0.0, 1.0);
	ALBEDO = mix(shade, lit, light);
	ALPHA = a * fade * puff.z;
}
